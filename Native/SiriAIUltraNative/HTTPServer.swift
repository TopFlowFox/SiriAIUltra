import Foundation
import Network
import Security

private let retentionEndpointPath = "/siri-llm/api/siriaiultra-retention"

private let retentionPanelScript = #"""
(function () {
  "use strict";
  var app = document.getElementById("app");
  if (!app) return;
  var token = new URLSearchParams(location.search).get("t") || "";
  var lastKeep = null;
  var scheduled = false;

  function el(tag, className, text) {
    var node = document.createElement(tag);
    if (className) node.className = className;
    if (text !== undefined) node.textContent = text;
    return node;
  }

  async function request(keep) {
    try {
      var response = await fetch("api/siriaiultra-retention", {
        method: "POST",
        credentials: "omit",
        cache: "no-store",
        headers: { "Content-Type": "application/json", "X-Siri-Token": token },
        body: JSON.stringify(keep === null ? {} : { keep: keep })
      });
      var data = await response.json().catch(function () { return { ok: false, error: "返回的内容看不懂。" }; });
      return data;
    } catch (error) {
      return { ok: false, error: "连不上本机服务。" };
    }
  }

  function showState(ui, keep) {
    ui.checkbox.checked = keep;
    ui.status.textContent = keep ? "已开启：卸载时保留，重装后自动恢复" : "已关闭：卸载时删除，重装后不会恢复";
  }

  async function initialLoad(ui) {
    ui.checkbox.disabled = true;
    ui.status.textContent = "正在读取…";
    var data = await request(null);
    if (data.ok) {
      lastKeep = Boolean(data.keep);
      showState(ui, lastKeep);
      ui.checkbox.disabled = false;
    } else {
      ui.status.textContent = "读取失败：" + (data.error || "请重新打开设置面板");
    }
  }

  function buildCard() {
    var card = el("section", "card", undefined);
    card.id = "siriaiultra-retention-card";
    var head = el("div", "card-head", undefined);
    var heading = el("div", "grow", undefined);
    heading.appendChild(el("h2", undefined, "卸载后保留设置与密钥"));
    heading.appendChild(el("p", "hint", "只保存在这台 Mac"));
    head.appendChild(heading);
    card.appendChild(head);

    var list = el("div", "list", undefined);
    var row = document.createElement("label");
    row.className = "row";
    row.htmlFor = "siriaiultra-retention-checkbox";
    var grow = el("div", "grow", undefined);
    grow.appendChild(el("div", undefined, "重装后自动恢复模型设置和 API 密钥"));
    var status = el("div", "hint", "正在读取…");
    status.id = "siriaiultra-retention-status";
    grow.appendChild(status);
    row.appendChild(grow);
    var checkbox = document.createElement("input");
    checkbox.type = "checkbox";
    checkbox.id = "siriaiultra-retention-checkbox";
    checkbox.setAttribute("role", "switch");
    checkbox.setAttribute("aria-label", "卸载后保留模型设置和 API 密钥");
    checkbox.disabled = true;
    row.appendChild(checkbox);
    list.appendChild(row);
    card.appendChild(list);
    card.appendChild(el("p", "foot", "开启后，卸载时会把 SiriLLMSettings 复制到仅 root 可读的本机文件，重新安装会自动恢复。\n关闭后，卸载会删除它，重装不会恢复。\n这份保留文件只保存在本机，不会上传到网络或同步到其他设备。"));

    checkbox.addEventListener("change", async function () {
      var want = checkbox.checked;
      checkbox.disabled = true;
      var data = await request(want);
      if (data.ok) {
        lastKeep = Boolean(data.keep);
        showState(ui, lastKeep);
      } else {
        checkbox.checked = lastKeep === null ? !want : lastKeep;
        status.textContent = "保存失败：" + (data.error || "请重新打开设置面板");
      }
      checkbox.disabled = false;
    });

    var ui = { checkbox: checkbox, status: status };
    initialLoad(ui);
    return card;
  }

  function ensure() {
    if (document.getElementById("siriaiultra-retention-card")) return;
    var title = document.querySelector("#app .page-title");
    var page = document.querySelector("#app .page");
    if (!title || !page || title.textContent !== "设置") return;
    page.appendChild(buildCard());
  }

  new MutationObserver(function () {
    if (scheduled) return;
    scheduled = true;
    setTimeout(function () { scheduled = false; ensure(); }, 0);
  }).observe(app, { childList: true, subtree: true });
  ensure();
})();
"""#

private let historyNavScript = #"""
(function () {
  "use strict";
  var app = document.getElementById("app");
  if (!app) return;
  var token = new URLSearchParams(location.search).get("t") || "";
  var scheduled = false;

  function ensure() {
    var nav = document.querySelector("#app nav.tabs");
    if (!nav || document.getElementById("siriaiultra-history-tab")) return;
    var button = document.createElement("button");
    button.type = "button";
    button.className = "tab";
    button.id = "siriaiultra-history-tab";
    button.setAttribute("aria-label", "查看聊天记录");

    var iconSpan = document.createElement("span");
    iconSpan.className = "ico";
    var svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
    svg.setAttribute("viewBox", "0 0 24 24");
    svg.setAttribute("width", "22");
    svg.setAttribute("height", "22");
    svg.setAttribute("fill", "none");
    svg.setAttribute("stroke", "currentColor");
    svg.setAttribute("stroke-width", "1.8");
    svg.setAttribute("stroke-linecap", "round");
    svg.setAttribute("stroke-linejoin", "round");
    svg.setAttribute("class", "ic");
    svg.setAttribute("aria-hidden", "true");
    var bubble = document.createElementNS("http://www.w3.org/2000/svg", "path");
    bubble.setAttribute("d", "M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z");
    svg.appendChild(bubble);
    iconSpan.appendChild(svg);

    var label = document.createElement("span");
    label.className = "tab-label";
    label.textContent = "聊天记录";
    button.appendChild(iconSpan);
    button.appendChild(label);
    button.addEventListener("click", function () {
      location.href = "history?t=" + encodeURIComponent(token);
    });
    nav.appendChild(button);
  }

  new MutationObserver(function () {
    if (scheduled) return;
    scheduled = true;
    setTimeout(function () { scheduled = false; ensure(); }, 0);
  }).observe(app, { childList: true, subtree: true });
  ensure();
})();
"""#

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

	private func panelTokenIsValid(_ candidate: String?) -> Bool {
		guard let candidate = candidate, !candidate.isEmpty,
			  let raw = store.read("SiriLLMPanelToken"),
			  let data = raw.data(using: .utf8),
			  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
			  let saved = object["token"] as? String, saved == candidate,
			  let time = (object["t"] as? NSNumber)?.doubleValue else { return false }
		let now = Date().timeIntervalSince1970 * 1000
		return now >= time && now - time < 2 * 60 * 60 * 1000
	}

	private func jsonHTTPResponse(_ status: Int, _ object: [String: Any]) -> HTTPResponse {
		guard let data = try? JSONSerialization.data(withJSONObject: object) else {
			return HTTPResponse(text: 500, "JSON 编码失败")
		}
		return HTTPResponse(status: status, headers: [
			"Content-Type": "application/json; charset=utf-8",
			"Cache-Control": "no-store",
			"X-Content-Type-Options": "nosniff",
		], body: data)
	}

	/// 设置面板里的「卸载后保留设置与密钥」开关。只读写本机布尔值，不接触密钥内容。
	private func handleKeyRetentionAPI(_ request: HTTPRequest) -> HTTPResponse {
		if request.method != "POST" { return jsonHTTPResponse(405, ["ok": false, "error": "只支持 POST。"]) }
		if let site = request.headers["sec-fetch-site"]?.lowercased(), site != "same-origin" {
			return jsonHTTPResponse(403, ["ok": false, "error": "不允许从别的网页调用。"])
		}
		guard panelTokenIsValid(request.headers["x-siri-token"]) else {
			return jsonHTTPResponse(401, ["ok": false, "error": "链接已过期，请回到设置里重新打开。"])
		}
		if !request.body.isEmpty {
			guard let object = try? JSONSerialization.jsonObject(with: request.body) as? [String: Any] else {
				return jsonHTTPResponse(400, ["ok": false, "error": "提交的内容不是 JSON 对象。"])
			}
			if let value = object["keep"] {
				guard let keep = value as? Bool else {
					return jsonHTTPResponse(400, ["ok": false, "error": "keep 必须是布尔值。"])
				}
				guard setKeepSettingsOnUninstall(layout, keep) else {
					return jsonHTTPResponse(500, ["ok": false, "error": "写入本机设置失败。"])
				}
				logInfo("[settings] 卸载后保留密钥：\(keep ? "开启" : "关闭")")
			}
		}
		return jsonHTTPResponse(200, ["ok": true, "keep": shouldKeepSettingsOnUninstall(layout)])
	}

	private func injectRetentionToggle(_ response: HTTPResponse) -> HTTPResponse {
		guard response.status == 200,
			  let html = String(data: response.body, encoding: .utf8),
			  html.contains("id=\"app\""), html.contains("id=\"layer\""),
			  let csp = response.headers.first(where: { $0.key.lowercased() == "content-security-policy" })?.value,
			  let range = csp.range(of: "nonce-") else { return response }
		let nonce = String(csp[range.upperBound...].prefix { $0.isHexDigit })
		guard !nonce.isEmpty, let close = html.range(of: "</body>", options: .backwards) else { return response }
		var updated = html
		updated.insert(contentsOf: "<script nonce=\"\(nonce)\">\(retentionPanelScript)</script>\n<script nonce=\"\(nonce)\">\(historyNavScript)</script>\n", at: close.lowerBound)
		var headers = response.headers
		headers["Content-Length"] = String(updated.utf8.count)
		return HTTPResponse(status: response.status, headers: headers, body: Data(updated.utf8))
	}

	private func htmlPageResponse(_ html: String, status: Int = 200) -> HTTPResponse {
		return HTTPResponse(status: status, headers: [
			"Content-Type": "text/html; charset=utf-8",
			"Cache-Control": "no-store",
			"Referrer-Policy": "no-referrer",
			"X-Content-Type-Options": "nosniff",
			"X-Frame-Options": "DENY",
			"Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'",
		], body: Data(html.utf8))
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
		if host == Const.oauthHost, path == retentionEndpointPath {
			logInfo("[local] settings-retention")
			return handleKeyRetentionAPI(request)
		}
		if host == Const.oauthHost, path == "/siri-llm/history" {
			let token = URLComponents(url: url, resolvingAgainstBaseURL: false)?
				.queryItems?.first(where: { $0.name == "t" })?.value
			guard panelTokenIsValid(token) else {
				return htmlPageResponse(renderChatHistoryExpiredPage(), status: 403)
			}
			logInfo("[local] chat-history")
			return htmlPageResponse(renderChatHistoryPage(layout, token: token ?? ""))
		}
		if host == Const.oauthHost, path == Const.entryPath || path.hasPrefix(Const.panelPath) {
			logInfo("[local] web \(path)")
			let response = await invoke("SiriLLM.web.js", timeout: 75, url: absolute, request: request)
			return injectRetentionToggle(response)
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
