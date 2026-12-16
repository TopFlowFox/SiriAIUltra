import Foundation
import Darwin

/// What the DeepSeek Harness plugin publishes in `~/.dsh/siriaiultra-bridge.json`.
struct HarnessBridgeInfo {
	let baseURL: String
	let token: String
	let sessionId: String?
	let workspace: String?
	/// `"harness"` hands Siri's requests to DSH; `"direct"` leaves the existing
	/// SiriAIUltra model configuration in charge while the bridge stays online.
	let backend: String
}

/// A loopback-only bridge from Siri's local HTTPS service to the DSH plugin.
/// The bridge talks the ordinary OpenAI-compatible Relay format, so the existing
/// `SiriAIUltra.request.js` keeps building the Siri SSE response.
enum HarnessBridge {
	static let discoveryName = "siriaiultra-bridge.json"
	private static let bridgeProtocol = 1

	static func candidatePaths() -> [String] {
		var candidates: [String] = []
		if let value = ProcessInfo.processInfo.environment["SIRIAIULTRA_DSH_BRIDGE_FILE"], !value.isEmpty {
			candidates.append(value)
		}
		if let value = ProcessInfo.processInfo.environment["DSH_HOME"], !value.isEmpty {
			candidates.append(value + "/" + discoveryName)
		}
		if let home = consoleUserHome() {
			candidates.append(home + "/.dsh/" + discoveryName)
		}
		candidates.append(NSHomeDirectory() + "/.dsh/" + discoveryName)
		// A console session may belong to a user other than the daemon's root.
		// Only consider normal home directories and only the fixed file name.
		if let users = try? FileManager.default.contentsOfDirectory(atPath: "/Users") {
			for user in users where !user.isEmpty {
				candidates.append("/Users/\(user)/.dsh/\(discoveryName)")
			}
		}
		var seen = Set<String>()
		return candidates.filter { seen.insert($0).inserted }
	}

	private static func consoleUserHome() -> String? {
		guard let result = try? runProcess("/usr/bin/stat", ["-f", "%Su", "/dev/console"], allowFailure: true),
			  result.status == 0 else { return nil }
		let user = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !user.isEmpty, user != "root", let passwd = getpwnam(user) else { return nil }
		return String(cString: passwd.pointee.pw_dir)
	}

	static func discover(paths: [String]? = nil) -> HarnessBridgeInfo? {
		let fileManager = FileManager.default
		for path in paths ?? candidatePaths() {
			guard let attributes = try? fileManager.attributesOfItem(atPath: path),
				  let size = attributes[.size] as? NSNumber, size.intValue > 0, size.intValue <= 64 * 1024,
				  let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
				  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
				  object["bridge"] as? String == "siriaiultra",
				  (object["protocol"] as? NSNumber)?.intValue == bridgeProtocol,
				  let base = object["baseUrl"] as? String,
				  let token = object["token"] as? String, !token.isEmpty,
				  let url = URL(string: base), isLoopback(url) else { continue }
			return HarnessBridgeInfo(
				baseURL: base.hasSuffix("/") ? String(base.dropLast()) : base,
				token: token,
				sessionId: object["sessionId"] as? String,
				workspace: object["workspace"] as? String,
				backend: (object["backend"] as? String) == "direct" ? "direct" : "harness"
			)
		}
		return nil
	}

	private static func isLoopback(_ url: URL) -> Bool {
		guard url.scheme?.lowercased() == "http", let host = url.host?.lowercased(),
			  ["127.0.0.1", "localhost", "::1", "[::1]"].contains(host),
			  url.port != nil else { return false }
		return url.path == "/api/siriaiultra" || url.path.hasPrefix("/api/siriaiultra/")
	}

	/// Cheap getter to know the bridge is really being served by the DSH plugin.
	static func isHealthy(_ info: HarnessBridgeInfo) async -> Bool {
		guard let url = URL(string: info.baseURL + "/status") else { return false }
		var request = URLRequest(url: url)
		request.httpMethod = "GET"
		request.timeoutInterval = 1.5
		request.cachePolicy = .reloadIgnoringLocalCacheData
		request.setValue("Bearer " + info.token, forHTTPHeaderField: "Authorization")
		do {
			let (data, response) = try await URLSession.shared.data(for: request)
			guard let http = response as? HTTPURLResponse, http.statusCode == 200, data.count <= 16 * 1024,
				  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
				  object["ok"] as? Bool == true,
				  object["bridge"] as? String == "siriaiultra",
				  (object["protocol"] as? NSNumber)?.intValue == bridgeProtocol else { return false }
			return true
		} catch {
			return false
		}
	}

	/// Small live status for the web control panel. The plugin's token-protected
	/// `/status` endpoint is the source; the browser never receives the token.
	static func liveStatus(_ info: HarnessBridgeInfo) async -> [String: Any] {
		guard let url = URL(string: info.baseURL + "/status") else { return offlineStatus(info) }
		var request = URLRequest(url: url)
		request.httpMethod = "GET"
		request.timeoutInterval = 2
		request.cachePolicy = .reloadIgnoringLocalCacheData
		request.setValue("Bearer " + info.token, forHTTPHeaderField: "Authorization")
		do {
			let (data, response) = try await URLSession.shared.data(for: request)
			guard let http = response as? HTTPURLResponse, http.statusCode == 200, data.count <= 64 * 1024,
				  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
				  object["ok"] as? Bool == true,
				  object["bridge"] as? String == "siriaiultra",
				  (object["protocol"] as? NSNumber)?.intValue == bridgeProtocol else { return offlineStatus(info) }
			var status = object
			status["online"] = true
			status["available"] = true
			return status
		} catch {
			return offlineStatus(info)
		}
	}

	static func offlineStatus(_ info: HarnessBridgeInfo) -> [String: Any] {
		var status: [String: Any] = [
			"ok": true,
			"online": false,
			"available": true,
			"backend": info.backend,
			"hasSession": info.sessionId != nil,
		]
		if let sessionId = info.sessionId { status["sessionId"] = sessionId }
		return status
	}

	/// Switch the plugin's backend and immediately return the fresh live status.
	static func switchBackend(_ info: HarnessBridgeInfo, to backend: String) async -> [String: Any] {
		guard let url = URL(string: info.baseURL + "/backend") else {
			return ["ok": false, "error": "DeepSeek Harness 桥接地址不对。"]
		}
		var request = URLRequest(url: url)
		request.httpMethod = "POST"
		request.timeoutInterval = 3
		request.setValue("Bearer " + info.token, forHTTPHeaderField: "Authorization")
		request.setValue("application/json", forHTTPHeaderField: "Content-Type")
		request.httpBody = try? JSONSerialization.data(withJSONObject: ["backend": backend])
		do {
			let (data, response) = try await URLSession.shared.data(for: request)
			let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
			guard let http = response as? HTTPURLResponse, http.statusCode == 200, object?["ok"] as? Bool == true else {
				return object ?? ["ok": false, "error": "切换失败。"]
			}
			return await liveStatus(info)
		} catch {
			return ["ok": false, "error": "切换失败：\(error.localizedDescription)"]
		}
	}

	/// Save the user's own settings, then point only the request bundle at the local
	/// OpenAI-compatible Relay endpoint. No model or key is written to the store.
	static func settingsOverlay(_ info: HarnessBridgeInfo, current: String?) -> String? {
		var settings: [String: String] = [:]
		if let current = current, let data = current.data(using: .utf8),
		   let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
			for (name, value) in saved {
				if let text = value as? String { settings[name] = text }
			}
		}
		settings["Provider"] = "relay"
		settings["RelayURL"] = info.baseURL + "/v1"
		settings["RelayKey"] = info.token
		settings["RelayModel"] = "siriaiultra-harness"
		settings["RelayFormat"] = "openai"
		// The request bundle uses this to keep all Harness turns in one local
		// chat-history conversation, keyed by the pinned Harness session ID.
		settings["HarnessSessionId"] = info.sessionId ?? "siriaiultra-harness"
		// siri-llm clamps the request timeout to 110 seconds. Keep the bridge
		// deadline below that too.
		settings["Timeout"] = "110"
		guard let data = try? JSONSerialization.data(withJSONObject: settings, options: []) else { return nil }
		return String(data: data, encoding: .utf8)
	}
}
