import Foundation
import Network
import Security

private func matches(_ pattern: String, _ text: String) -> Bool {
	return (try? NSRegularExpression(pattern: pattern))?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
}

private func normalizedHostHeader(_ value: String?) -> String {
	let raw = (value ?? "").trimmingCharacters(in: .whitespaces).lowercased()
	if raw.hasPrefix("["), let end = raw.firstIndex(of: "]") {
		return String(raw[raw.index(after: raw.startIndex)..<end])
	}
	return raw.split(separator: ":", maxSplits: 1).first.map(String.init)?.replacingOccurrences(of: "\\.$", with: "", options: .regularExpression) ?? raw
}

private func loadTLSIdentity(_ layout: Layout) throws -> SecIdentity {
	if !FileManager.default.fileExists(atPath: layout.certDir + "/identity.p12") {
		try exportIdentityP12(layout)
	}
	let data = try Data(contentsOf: URL(fileURLWithPath: layout.certDir + "/identity.p12"))
	var items: CFArray?
	let options: NSDictionary = [
		kSecImportExportPassphrase as String: identityPass as NSString,
		kSecImportToMemoryOnly as String: kCFBooleanTrue as Any,
	]
	let status = SecPKCS12Import(data as CFData, options as CFDictionary, &items)
	guard status == errSecSuccess,
		  let array = items as? [[String: Any]],
		  let dictionary = array.first,
		  let value = dictionary[kSecImportItemIdentity as String],
		  CFGetTypeID(value as CFTypeRef) == SecIdentityGetTypeID() else {
		throw ToolError.message("无法读取本地 TLS identity（SecPKCS12Import 返回 \(status)）")
	}
	return value as! SecIdentity
}

private final class ClientConnection {
	private static let registryLock = NSLock()
	private static var registry: [UUID: ClientConnection] = [:]

	private let id = UUID()
	let connection: NWConnection
	let queue: DispatchQueue
	let handler: (HTTPRequest) async -> HTTPResponse
	var buffer = Data()
	var sentContinue = false
	var responded = false

	init(connection: NWConnection, queue: DispatchQueue, handler: @escaping (HTTPRequest) async -> HTTPResponse) {
		self.connection = connection
		self.queue = queue
		self.handler = handler
		ClientConnection.registryLock.lock()
		ClientConnection.registry[id] = self
		ClientConnection.registryLock.unlock()
	}

	private func release() {
		ClientConnection.registryLock.lock()
		ClientConnection.registry.removeValue(forKey: id)
		ClientConnection.registryLock.unlock()
	}

	func start() {
		connection.stateUpdateHandler = { [weak self] state in
			switch state {
			case .failed, .cancelled:
				self?.connection.cancel()
				self?.release()
			default:
				break
			}
		}
		connection.start(queue: queue)
		receive()
	}

	private func receive() {
		connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
			guard let self = self else { return }
			if let data = data { self.buffer.append(data) }
			if error != nil {
				self.connection.cancel()
				self.release()
				return
			}
			self.process(isComplete: isComplete)
			if !self.responded && !isComplete { self.receive() }
		}
	}

	private func process(isComplete: Bool) {
		if responded { return }
		guard let head = parseRequestHead(buffer) else {
			if isComplete {
				connection.cancel()
				release()
			}
			return
		}
		if head.expectsContinue && !sentContinue {
			sentContinue = true
			connection.send(content: Data("HTTP/1.1 100 Continue\r\n\r\n".utf8), completion: .contentProcessed { _ in })
		}
		if head.isChunked {
			return send(HTTPResponse(text: 400, "不支持 chunked 请求体"))
		}
		if head.contentLength > 16 * 1024 * 1024 {
			return send(HTTPResponse(text: 413, "请求体超过 16 MB"))
		}
		let total = head.bodyStart + head.contentLength
		guard buffer.count >= total else {
			if isComplete { send(HTTPResponse(text: 400, "请求体不完整")) }
			return
		}
		let body = buffer.subdata(in: head.bodyStart..<total)
		let request = HTTPRequest(method: head.method, target: head.target, headers: head.headers, body: body)
		let isHead = head.method == "HEAD"
		Task {
			let response = await self.handler(request)
			self.send(response, headOnly: isHead)
		}
	}

	private func send(_ response: HTTPResponse, headOnly: Bool = false) {
		if responded { return }
		responded = true
		let data = encodeResponse(response, headOnly: headOnly)
		connection.send(content: data, completion: .contentProcessed { [weak self] _ in
			self?.connection.cancel()
			self?.release()
		})
	}
}

final class HTTPService {
	let layout: Layout
	let resourcesDir: String
	let bridge: JSContextBridge
	let forwarder = UpstreamForwarder()
	let store: KeyValueStore

	init(layout: Layout = defaultLayout, resourcesDir: String) {
		self.layout = layout
		self.resourcesDir = resourcesDir
		self.bridge = JSContextBridge(bundleDir: resourcesDir, storeDir: layout.storeDir)
		self.store = KeyValueStore(layout.storeDir)
	}

	private func serveStoredImage(_ path: String) -> HTTPResponse {
		let prefix = "/yabuli/image-generation/prod/final/siri-llm/"
		guard path.hasPrefix(prefix) else { return HTTPResponse(text: 404, "Not Found") }
		let name = String(path.dropFirst(prefix.count))
		let stem = name.split(separator: ".", maxSplits: 1).first.map(String.init) ?? ""
		guard !stem.isEmpty, stem.allSatisfy({ $0.isHexDigit }) else { return HTTPResponse(text: 404, "Not Found") }
		let key = "SiriLLMImage_" + stem
		guard let headText = store.read(key),
			  let head = try? JSONSerialization.jsonObject(with: Data(headText.utf8)) as? [String: Any],
			  var mime = head["mime"] as? String,
			  var base64 = head["b64"] as? String else {
			return HTTPResponse(text: 404, "Not Found")
		}
		let parts = head["parts"] as? Int ?? 1
		for index in 1..<max(1, parts) {
			guard let tailText = store.read("\(key)_\(index)"),
				  let tail = try? JSONSerialization.jsonObject(with: Data(tailText.utf8)) as? [String: Any],
				  let piece = tail["b64"] as? String else { return HTTPResponse(text: 404, "Not Found") }
			base64 += piece
		}
		guard let bytes = Data(base64Encoded: base64, options: .ignoreUnknownCharacters) else {
			return HTTPResponse(text: 404, "Not Found")
		}
		if mime.isEmpty { mime = "application/octet-stream" }
		return HTTPResponse(status: 200, headers: ["Content-Type": mime, "Cache-Control": "public, max-age=86400"], body: bytes)
	}

	private func invoke(_ bundle: String, timeout: TimeInterval, url: String, request: HTTPRequest) async -> HTTPResponse {
		let jsRequest = JSHTTPRequest(url: url, method: request.method, headers: request.headers, body: request.body)
		let result = await bridge.invoke(bundle: bundle, request: jsRequest, timeout: timeout)
		switch result {
		case .success(.response(let response)):
			return HTTPResponse(status: response.status, headers: response.headers, body: response.body)
		case .success(.passThrough):
			let host = normalizedHostHeader(request.headers["host"])
			return await forwarder.forward(request, host: host)
		case .failure(let error):
			logError("[js] \(bundle) 出错：\(error.localizedDescription)")
			return HTTPResponse(text: 502, "SiriAIUltra 本地网关内部错误")
		}
	}

	func handle(_ request: HTTPRequest) async -> HTTPResponse {
		let host = normalizedHostHeader(request.headers["host"])
		guard Const.managedHosts.contains(host) else {
			return HTTPResponse(text: 421, "未知主机")
		}
		let absolute = request.target.hasPrefix("http://") || request.target.hasPrefix("https://")
			? request.target
			: "https://\(host)" + (request.target.hasPrefix("/") ? request.target : "/" + request.target)
		guard let url = URL(string: absolute) else { return HTTPResponse(text: 400, "URL 不正确") }
		// Foundation 的 url.path 会去掉目录 URL 末尾的 `/`（/siri-llm/ → /siri-llm）。
		// 这里要保留它，否则设置面板正好会落到「未命中」而透传给真正的千问服务器。
		let path = url.path(percentEncoded: true).isEmpty ? "/" : url.path(percentEncoded: true)
		let pathWithQuery = path + (url.query.map { "?" + $0 } ?? "")

		if host == Const.imageHost, matches("^/yabuli/image-generation/prod/final/siri-llm/[0-9a-f]+\\.(?:png|jpg|webp)(?:\\?.*)?$", pathWithQuery) {
			logInfo("[local] image \(path)")
			return serveStoredImage(path)
		}
		if host == Const.siriHost, matches("^/v1/sessions/(?:[\\w-]+/)?responses(?:\\?.*)?$", pathWithQuery) {
			logInfo("[local] request \(path)")
			return await invoke("SiriLLM.request.js", timeout: 125, url: absolute, request: request)
		}
		if host == Const.oauthHost, path == Const.accountPath {
			logInfo("[local] account \(path)")
			return await invoke("SiriLLM.account.js", timeout: 35, url: absolute, request: request)
		}
		if host == Const.oauthHost, path == Const.entryPath || path.hasPrefix(Const.panelPath) {
			logInfo("[local] web \(path)")
			return await invoke("SiriLLM.web.js", timeout: 75, url: absolute, request: request)
		}
		logInfo("[pass] \(host)\(path)")
		return await forwarder.forward(request, host: host)
	}
}

final class SiriAIUltraDaemon {
	let service: HTTPService
	let port: UInt16

	init(layout: Layout = defaultLayout, resourcesDir: String, port: UInt16 = 443) {
		self.service = HTTPService(layout: layout, resourcesDir: resourcesDir)
		self.port = port
	}

	private func makeListener(queue: DispatchQueue) throws -> NWListener {
		let identity = try loadTLSIdentity(defaultLayout)
		let tls = NWProtocolTLS.Options()
		guard let secIdentity = sec_identity_create(identity) else {
			throw ToolError.message("无法创建 TLS identity")
		}
		sec_protocol_options_set_local_identity(tls.securityProtocolOptions, secIdentity)
		sec_protocol_options_add_tls_application_protocol(tls.securityProtocolOptions, "http/1.1")
		let params = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
		params.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host("127.0.0.1"), port: NWEndpoint.Port(rawValue: port)!)
		let listener = try NWListener(using: params)
		var counter = 0
		listener.newConnectionHandler = { [weak self] connection in
			guard let self = self else { connection.cancel(); return }
			counter += 1
			let connectionQueue = DispatchQueue(label: "com.neartop.siriaiultra.conn.\(counter)")
			let client = ClientConnection(connection: connection, queue: connectionQueue) { request in
				await self.service.handle(request)
			}
			client.start()
		}
		return listener
	}

	func run() async throws {
		let queue = DispatchQueue(label: "com.neartop.siriaiultra.listener")
		let listener = try makeListener(queue: queue)
		try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
			var started = false
			listener.stateUpdateHandler = { state in
				switch state {
				case .ready:
					if !started {
						started = true
						logInfo("[bridge] 监听 https://127.0.0.1:\(self.port)，接管 \(Const.managedHosts.joined(separator: ", "))")
						continuation.resume()
					}
				case .failed(let error):
					if !started {
						started = true
						continuation.resume(throwing: error)
					} else {
						logError("[bridge] listener failed: \(error)")
					}
				case .waiting(let error):
					if !started {
						started = true
						continuation.resume(throwing: error)
					}
				default:
					break
				}
			}
			listener.start(queue: queue)
		}
		let hostsGuard = HostsGuard(layout: service.layout)
		hostsGuard.start()
		// 保持服务运行；SIGTERM 由系统默认终止进程。
		while true {
			try? await Task.sleep(nanoseconds: 3_600_000_000_000)
		}
	}
}
