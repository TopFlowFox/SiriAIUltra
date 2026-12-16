import Foundation

struct HTTPRequest {
	let method: String
	let target: String
	let headers: [String: String]
	let body: Data
}

struct HTTPResponse {
	let status: Int
	var headers: [String: String]
	let body: Data

	init(status: Int, headers: [String: String] = [:], body: Data = Data()) {
		self.status = status
		self.headers = headers
		self.body = body
	}

	init(text status: Int, _ text: String, contentType: String = "text/plain; charset=utf-8") {
		self.status = status
		self.headers = ["Content-Type": contentType, "Cache-Control": "no-store"]
		self.body = Data(text.utf8)
	}
}

private let headerSeparator = Data("\r\n\r\n".utf8)

func httpReason(_ status: Int) -> String {
	switch status {
	case 100: return "Continue"
	case 200: return "OK"
	case 201: return "Created"
	case 204: return "No Content"
	case 301: return "Moved Permanently"
	case 302: return "Found"
	case 303: return "See Other"
	case 304: return "Not Modified"
	case 307: return "Temporary Redirect"
	case 308: return "Permanent Redirect"
	case 400: return "Bad Request"
	case 401: return "Unauthorized"
	case 403: return "Forbidden"
	case 404: return "Not Found"
	case 405: return "Method Not Allowed"
	case 409: return "Conflict"
	case 413: return "Payload Too Large"
	case 421: return "Misdirected Request"
	case 429: return "Too Many Requests"
	case 500: return "Internal Server Error"
	case 502: return "Bad Gateway"
	case 503: return "Service Unavailable"
	case 504: return "Gateway Timeout"
	default: return "Response"
	}
}

struct RequestHead {
	let method: String
	let target: String
	let headers: [String: String]
	let bodyStart: Int
	let contentLength: Int
	let isChunked: Bool
	let expectsContinue: Bool
}

func parseRequestHead(_ data: Data) -> RequestHead? {
	guard let headRange = data.range(of: headerSeparator) else { return nil }
	let headData = data.subdata(in: 0..<headRange.lowerBound)
	guard let headText = String(data: headData, encoding: .isoLatin1) else { return nil }
	let lines = headText.components(separatedBy: "\r\n")
	guard let first = lines.first else { return nil }
	let parts = first.split(separator: " ", maxSplits: 2).map(String.init)
	guard parts.count >= 3, parts[2].hasPrefix("HTTP/") else { return nil }
	var headers: [String: String] = [:]
	for line in lines.dropFirst() {
		guard let colon = line.firstIndex(of: ":") else { continue }
		let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
		let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
		headers[name] = value
	}
	let contentLength = max(0, Int(headers["content-length"] ?? "0") ?? 0)
	let chunked = (headers["transfer-encoding"] ?? "").lowercased().contains("chunked")
	return RequestHead(
		method: parts[0], target: parts[1], headers: headers,
		bodyStart: headRange.upperBound, contentLength: contentLength,
		isChunked: chunked, expectsContinue: (headers["expect"] ?? "").lowercased() == "100-continue"
	)
}

func encodeResponse(_ response: HTTPResponse, headOnly: Bool = false) -> Data {
	var headers = response.headers
	for name in Array(headers.keys) {
		if ["content-length", "connection", "transfer-encoding", "keep-alive", "date"].contains(name.lowercased()) {
			headers.removeValue(forKey: name)
		}
	}
	headers["Content-Length"] = String(response.body.count)
	headers["Connection"] = "close"
	var head = "HTTP/1.1 \(response.status) \(httpReason(response.status))\r\n"
	for (name, value) in headers { head += "\(name): \(value)\r\n" }
	head += "\r\n"
	var out = Data(head.utf8)
	if !headOnly { out.append(response.body) }
	return out
}

func decodeChunked(_ data: Data) -> Data? {
	var output = Data()
	var index = data.startIndex
	while true {
		guard let lineEnd = data[index...].range(of: Data("\r\n".utf8))?.lowerBound else { return nil }
		let line = String(data: data[index..<lineEnd], encoding: .isoLatin1) ?? ""
		let sizeText = line.split(separator: ";", maxSplits: 1).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
		guard let size = Int(sizeText, radix: 16) else { return nil }
		let chunkStart = data.index(lineEnd, offsetBy: 2)
		if size == 0 {
			return output
		}
		guard let chunkEnd = data.index(chunkStart, offsetBy: size, limitedBy: data.endIndex) else { return nil }
		output.append(data[chunkStart..<chunkEnd])
		index = chunkEnd
		if data[index...].starts(with: Data("\r\n".utf8)) {
			index = data.index(index, offsetBy: 2)
		}
	}
}

func parseHTTPResponse(_ data: Data) throws -> HTTPResponse {
	guard let headRange = data.range(of: headerSeparator) else {
		throw ToolError.message("上游返回了无法解析的 HTTP 响应")
	}
	let headData = data.subdata(in: 0..<headRange.lowerBound)
	guard let headText = String(data: headData, encoding: .isoLatin1) else { throw ToolError.message("上游响应不是文本") }
	let lines = headText.components(separatedBy: "\r\n")
	guard let first = lines.first else { throw ToolError.message("上游响应为空") }
	let statusParts = first.split(separator: " ", maxSplits: 2).map(String.init)
	guard statusParts.count >= 2, let status = Int(statusParts[1]) else { throw ToolError.message("上游状态行不正确") }
	var headers: [String: String] = [:]
	for line in lines.dropFirst() {
		guard let colon = line.firstIndex(of: ":") else { continue }
		let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
		let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
		headers[name] = value
	}
	var body = Data(data[headRange.upperBound...])
	if (headers["transfer-encoding"] ?? "").lowercased().contains("chunked") {
		guard let decoded = decodeChunked(body) else { throw ToolError.message("上游 chunked 响应无法解码") }
		body = decoded
	} else if let lengthText = headers["content-length"], let length = Int(lengthText) {
		if body.count > length { body = Data(body.prefix(length)) }
	}
	headers.removeValue(forKey: "transfer-encoding")
	headers.removeValue(forKey: "connection")
	headers.removeValue(forKey: "keep-alive")
	headers.removeValue(forKey: "content-length")
	return HTTPResponse(status: status, headers: headers, body: body)
}
