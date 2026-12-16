import Foundation
import Network

final class UpstreamForwarder {
	private let lock = NSLock()
	private var cache: [String: (expires: Date, address: String)] = [:]
	private let queue = DispatchQueue(label: "com.neartop.siriaiultra.upstream")

	private func resolve(_ host: String) throws -> String {
		lock.lock()
		if let entry = cache[host], entry.expires > Date() {
			lock.unlock()
			return entry.address
		}
		lock.unlock()

		// 本机的系统 DNS 服务器偶尔会拒绝普通查询（系统自己的 DoH 仍可用），
		// 所以这里显式问公共 DNS，并使用 dig 绕过 /etc/hosts。
		var address: String?
		for server in ["223.5.5.5", "223.6.6.6", "119.29.29.29", "8.8.8.8"] {
			let result = try runProcess("/usr/bin/dig", ["@\(server)", "+short", "+time=2", "+tries=1", host, "A"], allowFailure: true)
			guard result.status == 0 else { continue }
			address = result.stdout
				.split(separator: "\n")
				.map { $0.trimmingCharacters(in: .whitespaces) }
				.first { value in
					let parts = value.split(separator: ".")
					return parts.count == 4 && parts.allSatisfy { Int($0) != nil && (0...255).contains(Int($0)!) }
				}
			if address != nil { break }
		}
		guard let address = address else {
			throw ToolError.message("解析不到 \(host) 的真实地址")
		}
		lock.lock()
		cache[host] = (Date().addingTimeInterval(300), address)
		lock.unlock()
		return address
	}

	private func makeConnection(ip: String, host: String) -> NWConnection {
		let tls = NWProtocolTLS.Options()
		sec_protocol_options_set_tls_server_name(tls.securityProtocolOptions, host)
		sec_protocol_options_add_tls_application_protocol(tls.securityProtocolOptions, "http/1.1")
		let params = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
		return NWConnection(host: NWEndpoint.Host(ip), port: NWEndpoint.Port(rawValue: 443)!, using: params)
	}

	private func waitReady(_ connection: NWConnection, queue: DispatchQueue) async throws {
		try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
			var completed = false
			connection.stateUpdateHandler = { state in
				guard !completed else { return }
				switch state {
				case .ready:
					completed = true
					continuation.resume()
				case .failed(let error):
					completed = true
					continuation.resume(throwing: error)
				case .waiting(let error):
					completed = true
					continuation.resume(throwing: error)
				default:
					break
				}
			}
			connection.start(queue: queue)
		}
	}

	private func sendAll(_ connection: NWConnection, data: Data) async throws {
		try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
			connection.send(content: data, completion: .contentProcessed { error in
				if let error = error { continuation.resume(throwing: error) }
				else { continuation.resume() }
			})
		}
	}

	private func readAll(_ connection: NWConnection) async throws -> Data {
		var output = Data()
		while true {
			let result: (Data?, Bool) = try await withCheckedThrowingContinuation { continuation in
				connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, isComplete, error in
					if let error = error { continuation.resume(throwing: error) }
					else { continuation.resume(returning: (data, isComplete)) }
				}
			}
			if let data = result.0 { output.append(data) }
			if result.1 { break }
		}
		return output
	}

	func forward(_ request: HTTPRequest, host: String) async -> HTTPResponse {
		do {
			let address = try resolve(host)
			let connection = makeConnection(ip: address, host: host)
			try await waitReady(connection, queue: queue)
			defer { connection.cancel() }

			let headline = "\(request.method) \(request.target) HTTP/1.1\r\n"
			var headers = request.headers
			for name in Array(headers.keys) {
				let lower = name.lowercased()
				if ["connection", "content-length", "transfer-encoding", "accept-encoding", "keep-alive"].contains(lower) {
					headers.removeValue(forKey: name)
				}
			}
			headers["Host"] = host
			headers["Connection"] = "close"
			headers["Accept-Encoding"] = "identity"
			if !request.body.isEmpty || request.method == "POST" || request.method == "PUT" || request.method == "PATCH" {
				headers["Content-Length"] = String(request.body.count)
			}
			var raw = Data(headline.utf8)
			for (name, value) in headers { raw.append(Data("\(name): \(value)\r\n".utf8)) }
			raw.append(Data("\r\n".utf8))
			raw.append(request.body)

			try await sendAll(connection, data: raw)
			let responseData = try await readAll(connection)
			return try parseHTTPResponse(responseData)
		} catch {
			return HTTPResponse(text: 502, "上游连接失败：\(error.localizedDescription)")
		}
	}
}
