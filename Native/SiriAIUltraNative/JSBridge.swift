import Foundation
import JavaScriptCore

struct JSHTTPRequest {
	/// 完整 URL，例如 https://prod-yabuli.qianwen.com/v1/sessions/responses
	let url: String
	let method: String
	let headers: [String: String]
	let body: Data
}

struct JSHTTPResponse {
	let status: Int
	let headers: [String: String]
	let body: Data
}

enum JSPayload {
	case passThrough
	case response(JSHTTPResponse)
}

private let defaultArgumentJSON = #"{"Provider":"grok","GrokKey":"","GrokModel":"grok-4.7","ClaudeKey":"","ClaudeModel":"claude-sonnet-5-5","OpenAIKey":"","OpenAIModel":"gpt-6-luna","GeminiKey":"","GeminiModel":"gemini-3.5-flash-lite","DeepSeekKey":"","DeepSeekModel":"deepseek-flash","RelayURL":"","RelayKey":"","RelayModel":"","RelayFormat":"openai","ImageProvider":"","ImageModel":"","SystemPrompt":"","ComposePrompt":"","VisionPrompt":"","MaxTokens":"","Timeout":"60","Policy":"","AccountText":"{model} · {balance}","EnableChat":"1","EnableCompose":"1","EnableVision":"1","EnableAccount":"1","LogLevel":"WARN"}"#

private let bootstrapJS = #"""
var console = {
  log: function() { __siriLog(Array.prototype.map.call(arguments, function(x) { try { return String(x); } catch (e) { return ""; } }).join(" ")); },
  info: function() { console.log.apply(console, arguments); },
  warn: function() { console.log.apply(console, arguments); },
  error: function() { console.log.apply(console, arguments); }
};
var __siriTimers = {};
var __siriTimerSeq = 1;
function setTimeout(fn, ms) {
  var id = __siriTimerSeq++;
  __siriTimers[id] = fn;
  __siriStartTimer(id, Number(ms) || 0);
  return id;
}
function clearTimeout(id) {
  delete __siriTimers[id];
  __siriCancelTimer(Number(id));
}
globalThis.__siriFireTimer = function(id) {
  var fn = __siriTimers[id];
  if (fn) { delete __siriTimers[id]; try { fn(); } catch (e) { __siriLog("timer error: " + e); } }
};
var $persistentStore = {
  read: function(key) { var v = __siriStoreRead(String(key)); return v === undefined ? null : v; },
  write: function(value, key) {
    if (value === null || value === undefined) return __siriStoreWrite(null, String(key));
    return __siriStoreWrite(String(value), String(key));
  }
};
var $httpClient = {};
["get", "post", "put", "delete", "head", "options", "patch"].forEach(function(method) {
  $httpClient[method] = function(options, callback) {
    if (typeof options === "string") options = { url: options };
    try {
      __siriHttp(method.toUpperCase(), JSON.stringify(options || {}), callback);
    } catch (e) {
      callback(String(e));
    }
  };
});
var $notification = {
  post: function(title, subtitle, body) {
    __siriLog("notification: " + [title, subtitle, body].filter(function(x) { return x !== undefined && x !== null; }).join(" | "));
  }
};
globalThis.__siriB64ToBytes = function(b64) {
  var alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  var table = {};
  for (var i = 0; i < alphabet.length; i++) table[alphabet.charAt(i)] = i;
  var clean = String(b64).replace(/[^A-Za-z0-9+/=]/g, "");
  var padding = clean.slice(-2) === "==" ? 2 : (clean.slice(-1) === "=" ? 1 : 0);
  var out = new Uint8Array(Math.floor(clean.length * 3 / 4) - padding);
  var j = 0;
  for (var p = 0; p < clean.length; p += 4) {
    var a = table[clean.charAt(p)] || 0;
    var b = table[clean.charAt(p + 1)] || 0;
    var c = table[clean.charAt(p + 2)] || 0;
    var d = table[clean.charAt(p + 3)] || 0;
    out[j++] = (a << 2) | (b >> 4);
    if (j < out.length) out[j++] = ((b & 15) << 4) | (c >> 2);
    if (j < out.length) out[j++] = ((c & 3) << 6) | d;
  }
  return out;
};
"""#

final class JSContextBridge {
	let bundleDir: String
	private let store: KeyValueStore
	private let queue = DispatchQueue(label: "com.neartop.siriaiultra.jsc")
	private var active: [UUID: JSSession] = [:]

	init(bundleDir: String, storeDir: String) {
		self.bundleDir = bundleDir
		self.store = KeyValueStore(storeDir)
	}

	func invoke(bundle: String, request: JSHTTPRequest, timeout: TimeInterval, storeOverrides: [String: String] = [:]) async -> Result<JSPayload, Error> {
		return await withCheckedContinuation { continuation in
			queue.async {
				let id = UUID()
				let session = JSSession(
					id: id, bundle: bundle, bundleDir: self.bundleDir, store: self.store, queue: self.queue,
					request: request, storeOverrides: storeOverrides,
					completion: { [weak self] result in
						self?.active.removeValue(forKey: id)
						continuation.resume(returning: result)
					}
				)
				self.active[id] = session
				session.start(timeout: timeout)
			}
		}
	}
}

private final class JSSession {
	let id: UUID
	let bundleName: String
	let context: JSContext
	let queue: DispatchQueue
	let store: KeyValueStore
	let storeOverrides: [String: String]
	let request: JSHTTPRequest
	let completion: (Result<JSPayload, Error>) -> Void
	var finished = false
	var sessionURL: URLSession?

	init(id: UUID, bundle: String, bundleDir: String, store: KeyValueStore, queue: DispatchQueue, request: JSHTTPRequest, storeOverrides: [String: String] = [:], completion: @escaping (Result<JSPayload, Error>) -> Void) {
		self.id = id
		self.bundleName = bundle
		self.context = JSContext()!
		self.queue = queue
		self.store = store
		self.storeOverrides = storeOverrides
		self.request = request
		self.completion = completion
		self.bundleDir = bundleDir
	}

	let bundleDir: String

	func start(timeout: TimeInterval) {
		let context = self.context
		context.exceptionHandler = { [weak self] _, exception in
			self?.log("JS 异常：\(exception?.toString() ?? "未知")")
		}

		setupGlobals()
		let config = URLSessionConfiguration.ephemeral
		config.requestCachePolicy = .reloadIgnoringLocalCacheData
		config.urlCache = nil
		config.timeoutIntervalForResource = 180
		self.sessionURL = URLSession(configuration: config)

		queue.asyncAfter(deadline: .now() + timeout) { [weak self] in
			guard let self = self, !self.finished else { return }
			self.finish(.failure(ToolError.message("JS 脚本在 \(Int(timeout)) 秒内没有调用 $done")))
		}

		let path = bundleDir + "/" + bundleName
		guard let script = try? String(contentsOfFile: path, encoding: .utf8) else {
			finish(.failure(ToolError.message("找不到 JS 资源：\(bundleName)")))
			return
		}
		context.evaluateScript(script, withSourceURL: URL(fileURLWithPath: path))
		if context.exception != nil {
			finish(.failure(ToolError.message("JS 脚本启动异常：\(context.exception?.toString() ?? "未知")")))
		}
	}

	private func log(_ message: String) {
		logInfo("[js] \(message)")
	}

	private func setFunction(_ name: String, _ block: @escaping @convention(block) () -> Void) {
		context.setObject(unsafeBitCast(block, to: AnyObject.self), forKeyedSubscript: name as NSString)
	}

	private func setupGlobals() {
		let context = self.context
		let logBlock: @convention(block) (String) -> Void = { [weak self] text in self?.log(text) }
		context.setObject(unsafeBitCast(logBlock, to: AnyObject.self), forKeyedSubscript: "__siriLog" as NSString)

		let doneBlock: @convention(block) (JSValue?) -> Void = { [weak self] payload in
			self?.handleDone(payload)
		}
		context.setObject(unsafeBitCast(doneBlock, to: AnyObject.self), forKeyedSubscript: "$done" as NSString)

		let storeRead: @convention(block) (String) -> String? = { [weak self] key in
			if let override = self?.storeOverrides[key] { return override }
			return self?.store.read(key)
		}
		context.setObject(unsafeBitCast(storeRead, to: AnyObject.self), forKeyedSubscript: "__siriStoreRead" as NSString)
		let storeWrite: @convention(block) (String?, String) -> Bool = { [weak self] value, key in
			self?.store.write(value, key) ?? false
		}
		context.setObject(unsafeBitCast(storeWrite, to: AnyObject.self), forKeyedSubscript: "__siriStoreWrite" as NSString)

		let httpBlock: @convention(block) (String, String, JSValue?) -> Void = { [weak self] method, json, callback in
			self?.startHTTP(method: method, json: json, callback: callback)
		}
		context.setObject(unsafeBitCast(httpBlock, to: AnyObject.self), forKeyedSubscript: "__siriHttp" as NSString)

		let startTimer: @convention(block) (Int, Double) -> Void = { [weak self] id, ms in
			guard let self = self else { return }
			self.queue.asyncAfter(deadline: .now() + max(0, ms) / 1000.0) { [weak self] in
				guard let self = self, !self.finished else { return }
				self.context.evaluateScript("globalThis.__siriFireTimer(\(id))")
			}
		}
		context.setObject(unsafeBitCast(startTimer, to: AnyObject.self), forKeyedSubscript: "__siriStartTimer" as NSString)
		let cancelTimer: @convention(block) (Int) -> Void = { _ in }
		context.setObject(unsafeBitCast(cancelTimer, to: AnyObject.self), forKeyedSubscript: "__siriCancelTimer" as NSString)

		context.evaluateScript(bootstrapJS)

		let requestObject = JSValue(newObjectIn: context)!
		requestObject.setObject(request.url, forKeyedSubscript: "url")
		requestObject.setObject(request.method, forKeyedSubscript: "method")
		let headersObject = JSValue(newObjectIn: context)!
		for (name, value) in request.headers { headersObject.setObject(value, forKeyedSubscript: name as NSString) }
		requestObject.setObject(headersObject, forKeyedSubscript: "headers")
		requestObject.setObject(String(data: request.body, encoding: .utf8) ?? "", forKeyedSubscript: "body")
		context.setObject(requestObject, forKeyedSubscript: "$request" as NSString)
		context.setObject(defaultArgumentJSON, forKeyedSubscript: "$argument" as NSString)
		context.setObject([
			"surge-version": "5.5.0",
			"surge-build": "native",
			"system": "macOS",
			"language": "zh-Hans",
		] as [String: Any], forKeyedSubscript: "$environment" as NSString)
		context.setObject([
			"name": "SiriAIUltra",
			"type": "http-request",
			"startTime": Date().timeIntervalSince1970,
			"sessionID": "native",
			"binaryBodyMode": false,
		] as [String: Any], forKeyedSubscript: "$script" as NSString)
	}

	private func handleDone(_ payload: JSValue?) {
		if finished { return }
		guard let value = payload ?? JSValue(undefinedIn: context) else {
			finish(.success(.passThrough))
			return
		}
		guard value.isObject else {
			finish(.success(.passThrough))
			return
		}
		let response = value.objectForKeyedSubscript("response")
		guard let response = response, !response.isUndefined, response.isObject else {
			finish(.success(.passThrough))
			return
		}
		let status = Int(response.objectForKeyedSubscript("status").toInt32())
		var headers: [String: String] = [:]
		if let dictionary = response.objectForKeyedSubscript("headers").toDictionary() as? [String: Any] {
			for (name, value) in dictionary { headers[name] = String(describing: value) }
		}
		let bodyValue = response.objectForKeyedSubscript("body")
		var body = Data()
		if let bodyValue = bodyValue, !bodyValue.isUndefined {
			if bodyValue.isString {
				body = Data((bodyValue.toString() ?? "").utf8)
			} else if bodyValue.isArray {
				body = Data((bodyValue.toString() ?? "").utf8)
			} else {
				body = Data((bodyValue.toString() ?? "").utf8)
			}
		}
		finish(.success(.response(JSHTTPResponse(status: status, headers: headers, body: body))))
	}

	private func finish(_ result: Result<JSPayload, Error>) {
		if finished { return }
		finished = true
		sessionURL?.invalidateAndCancel()
		completion(result)
	}

	private func startHTTP(method: String, json: String, callback: JSValue?) {
		guard let data = json.data(using: .utf8),
			  let options = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
			  let urlString = options["url"] as? String,
			  let url = URL(string: urlString),
			  let callback = callback, callback.isObject else {
			if let cb = callback, cb.isObject { cb.call(withArguments: ["$httpClient 参数不对"]) }
			return
		}
		var request = URLRequest(url: url)
		request.httpMethod = method
		request.timeoutInterval = max(1, (options["timeout"] as? Double) ?? 5)
		if let headers = options["headers"] as? [String: Any] {
			for (name, value) in headers { request.setValue(String(describing: value), forHTTPHeaderField: name) }
		}
		if method != "GET" && method != "HEAD", let body = options["body"] {
			if let text = body as? String { request.httpBody = Data(text.utf8) }
			else if let object = try? JSONSerialization.data(withJSONObject: body) { request.httpBody = object }
		}
		let binary = (options["binary-mode"] as? Bool) ?? (options["binaryMode"] as? Bool) ?? false
		guard let session = sessionURL else { return }
		session.dataTask(with: request) { [weak self] data, response, error in
			guard let self = self else { return }
			self.queue.async {
				guard !self.finished else { return }
				if let error = error {
					callback.call(withArguments: [error.localizedDescription])
					return
				}
				guard let http = response as? HTTPURLResponse else {
					callback.call(withArguments: ["$httpClient 没有收到 HTTP 响应"])
					return
				}
				let responseObject = JSValue(newObjectIn: self.context)!
				responseObject.setObject(http.statusCode, forKeyedSubscript: "status")
				let headers = JSValue(newObjectIn: self.context)!
				for (key, value) in http.allHeaderFields {
					headers.setObject(String(describing: value), forKeyedSubscript: String(describing: key) as NSString)
				}
				responseObject.setObject(headers, forKeyedSubscript: "headers")
				let payload = data ?? Data()
				let bodyValue: JSValue
				if binary { bodyValue = self.makeUint8Array(payload) }
				else { bodyValue = JSValue(object: String(data: payload, encoding: .utf8) ?? "", in: self.context) }
				callback.call(withArguments: [JSValue(nullIn: self.context), responseObject, bodyValue])
			}
		}.resume()
	}

	private func makeUint8Array(_ data: Data) -> JSValue {
		// 直接走 JS 的 Uint8Array 构造器。macOS 的 C API JSObjectMakeTypedArray
		// 在这个 JSCore 环境里创建出来的对象 ArrayBuffer.isView 为 false，不能
		// 用来给 siri-llm 的图片下载。用 base64 参数传给 JS 再解码更可靠。
		let bytesFunction = context.evaluateScript("globalThis.__siriB64ToBytes")
		return bytesFunction?.call(withArguments: [data.base64EncodedString()]) ?? JSValue(undefinedIn: context)!
	}
}
