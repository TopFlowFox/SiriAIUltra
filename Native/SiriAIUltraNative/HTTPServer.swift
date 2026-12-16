import Foundation
import Network
import Security

private let retentionEndpointPath = "/siri-llm/api/siriaiultra-retention"
private let harnessConnectionAPIPath = "/siri-llm/api/connection"

private let retentionPanelScript = #"""
(function () {
  "use strict";
  var app = document.getElementById("app");
  if (!app) return;
  var token = new URLSearchParams(location.search).get("t") || "";
  var lastKeep = null;
  var TEXT = {"en": {"返回的内容看不懂。": "Couldn't read the response.", "连不上本机服务。": "Can't reach the local service.", "已开启：卸载时保留，重装后自动恢复": "On: kept on uninstall, restored after reinstalling", "已关闭：卸载时删除，重装后不会恢复": "Off: deleted on uninstall, not restored after reinstalling", "正在读取…": "Reading…", "读取失败：": "Failed to load: ", "请重新打开设置面板": "Reopen the settings panel.", "卸载后保留设置与密钥": "Keep settings and keys after uninstalling", "只保存在这台 Mac": "Stored only on this Mac", "重装后自动恢复模型设置和 API 密钥": "Restore model settings and API keys automatically after reinstalling", "卸载后保留模型设置和 API 密钥": "Keep model settings and API keys after uninstalling", "开启后，卸载时会把 SiriAIUltraSettings 复制到仅 root 可读的本机文件，重新安装会自动恢复。\n关闭后，卸载会删除它，重装不会恢复。\n这份保留文件只保存在本机，不会上传到网络或同步到其他设备。": "On: uninstalling copies SiriAIUltraSettings to a local file readable only by root, and reinstalling restores it automatically.\nOff: uninstalling deletes it and reinstalling won't restore it.\nThis backup stays only on this Mac and is never uploaded or synced.", "保存失败：": "Failed to save: ", "设置": "Settings"}, "ja": {"返回的内容看不懂。": "応答を読み取れませんでした。", "连不上本机服务。": "ローカルサービスに接続できません。", "已开启：卸载时保留，重装后自动恢复": "オン：アンインストール時に保持し、再インストール後に自動で復元します", "已关闭：卸载时删除，重装后不会恢复": "オフ：アンインストール時に削除し、再インストールしても復元しません", "正在读取…": "読み込み中…", "读取失败：": "読み込みに失敗しました：", "请重新打开设置面板": "設定パネルを開き直してください。", "卸载后保留设置与密钥": "アンインストール後も設定とキーを保持", "只保存在这台 Mac": "この Mac にだけ保存", "重装后自动恢复模型设置和 API 密钥": "再インストール後にモデル設定と API キーを自動復元", "卸载后保留模型设置和 API 密钥": "アンインストール後もモデル設定と API キーを保持", "开启后，卸载时会把 SiriAIUltraSettings 复制到仅 root 可读的本机文件，重新安装会自动恢复。\n关闭后，卸载会删除它，重装不会恢复。\n这份保留文件只保存在本机，不会上传到网络或同步到其他设备。": "オン：アンインストール時に SiriAIUltraSettings を root だけが読めるローカルファイルへコピーし、再インストールすると自動で復元します。\nオフ：アンインストール時に削除され、再インストールしても復元されません。\nこの保管ファイルはこの Mac にだけあり、ネットワークへ送信したり他の端末と同期したりしません。", "保存失败：": "保存に失敗しました：", "设置": "設定"}, "ko": {"返回的内容看不懂。": "응답을 읽을 수 없습니다.", "连不上本机服务。": "로컬 서비스에 연결할 수 없습니다.", "已开启：卸载时保留，重装后自动恢复": "켜짐: 제거할 때 보관하고 다시 설치하면 자동으로 복원합니다", "已关闭：卸载时删除，重装后不会恢复": "꺼짐: 제거할 때 삭제되며 다시 설치해도 복원되지 않습니다", "正在读取…": "읽는 중…", "读取失败：": "불러오기 실패: ", "请重新打开设置面板": "설정 패널을 다시 여세요.", "卸载后保留设置与密钥": "제거 후에도 설정과 키 보관", "只保存在这台 Mac": "이 Mac에만 저장", "重装后自动恢复模型设置和 API 密钥": "다시 설치하면 모델 설정과 API 키 자동 복원", "卸载后保留模型设置和 API 密钥": "제거 후에도 모델 설정과 API 키 보관", "开启后，卸载时会把 SiriAIUltraSettings 复制到仅 root 可读的本机文件，重新安装会自动恢复。\n关闭后，卸载会删除它，重装不会恢复。\n这份保留文件只保存在本机，不会上传到网络或同步到其他设备。": "켜짐: 제거할 때 SiriAIUltraSettings를 root만 읽을 수 있는 로컬 파일로 복사하며, 다시 설치하면 자동으로 복원됩니다.\n꺼짐: 제거할 때 삭제되며 다시 설치해도 복원되지 않습니다.\n이 보관 파일은 이 Mac에만 있으며 네트워크로 업로드하거나 다른 기기와 동기화하지 않습니다.", "保存失败：": "저장 실패: ", "设置": "설정"}};
  function lang() {
    var code = String((document.documentElement || {}).lang || "zh").toLowerCase().split("-")[0];
    return code === "en" || code === "ja" || code === "ko" ? code : "zh";
  }
  function t(text) {
    var table = TEXT[lang()] || {};
    return table[text] || text;
  }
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
      var data = await response.json().catch(function () { return { ok: false, error: t("返回的内容看不懂。") }; });
      return data;
    } catch (error) {
      return { ok: false, error: t("连不上本机服务。") };
    }
  }

  function showState(ui, keep) {
    ui.checkbox.checked = keep;
    ui.status.textContent = keep ? t("已开启：卸载时保留，重装后自动恢复") : t("已关闭：卸载时删除，重装后不会恢复");
  }

  async function initialLoad(ui) {
    ui.checkbox.disabled = true;
    ui.status.textContent = t("正在读取…");
    var data = await request(null);
    if (data.ok) {
      lastKeep = Boolean(data.keep);
      showState(ui, lastKeep);
      ui.checkbox.disabled = false;
    } else {
      ui.status.textContent = t("读取失败：") + (data.error || t("请重新打开设置面板"));
    }
  }

  function buildCard() {
    var card = el("section", "card", undefined);
    card.id = "siriaiultra-retention-card";
    var head = el("div", "card-head", undefined);
    var heading = el("div", "grow", undefined);
    heading.appendChild(el("h2", undefined, t("卸载后保留设置与密钥")));
    heading.appendChild(el("p", "hint", t("只保存在这台 Mac")));
    head.appendChild(heading);
    card.appendChild(head);

    var list = el("div", "list", undefined);
    var row = document.createElement("label");
    row.className = "row";
    row.htmlFor = "siriaiultra-retention-checkbox";
    var grow = el("div", "grow", undefined);
    grow.appendChild(el("div", undefined, t("重装后自动恢复模型设置和 API 密钥")));
    var status = el("div", "hint", t("正在读取…"));
    status.id = "siriaiultra-retention-status";
    grow.appendChild(status);
    row.appendChild(grow);
    var checkbox = document.createElement("input");
    checkbox.type = "checkbox";
    checkbox.id = "siriaiultra-retention-checkbox";
    checkbox.setAttribute("role", "switch");
    checkbox.setAttribute("aria-label", t("卸载后保留模型设置和 API 密钥"));
    checkbox.disabled = true;
    row.appendChild(checkbox);
    list.appendChild(row);
    card.appendChild(list);
    card.appendChild(el("p", "foot", t("开启后，卸载时会把 SiriAIUltraSettings 复制到仅 root 可读的本机文件，重新安装会自动恢复。\n关闭后，卸载会删除它，重装不会恢复。\n这份保留文件只保存在本机，不会上传到网络或同步到其他设备。")));

    checkbox.addEventListener("change", async function () {
      var want = checkbox.checked;
      checkbox.disabled = true;
      var data = await request(want);
      if (data.ok) {
        lastKeep = Boolean(data.keep);
        showState(ui, lastKeep);
      } else {
        checkbox.checked = lastKeep === null ? !want : lastKeep;
        status.textContent = t("保存失败：") + (data.error || t("请重新打开设置面板"));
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
    if (!title || !page || title.textContent !== t("设置")) return;
    // 用和普通卡片相同的 .slot 容器，才能拿到卡与卡之间的 12px 间距。
    var slot = el("div", "slot", undefined);
    slot.appendChild(buildCard());
    // 设置页的最后一张固定卡片是「关于」。把保留设置插到它前面，
    // 这样关于总在最底下，同时和其他卡片保持一致的间距。
    var about = null;
    for (var i = page.children.length - 1; i >= 0; i--) {
      var child = page.children[i];
      if (child.classList && child.classList.contains("slot")) { about = child; break; }
    }
    if (about) page.insertBefore(slot, about);
    else page.appendChild(slot);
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
		let key = "SiriAIUltraImage_" + stem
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

	private func invoke(_ bundle: String, timeout: TimeInterval, url: String, request: HTTPRequest, storeOverrides: [String: String] = [:]) async -> HTTPResponse {
		let jsRequest = JSHTTPRequest(url: url, method: request.method, headers: request.headers, body: request.body)
		let result = await bridge.invoke(bundle: bundle, request: jsRequest, timeout: timeout, storeOverrides: storeOverrides)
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
			  let raw = store.read("SiriAIUltraPanelToken"),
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

	/// 控制面板的「连接」页：读取 DSH 插件状态，或切换 Harness / 自有模型。
	/// 仍然只接受本机面板自己的访问令牌，并且只访问发现文件里登记的 loopback 地址。
	private func handleHarnessConnectionAPI(_ request: HTTPRequest) async -> HTTPResponse {
		if request.method != "POST" { return jsonHTTPResponse(405, ["ok": false, "error": "只支持 POST。"]) }
		if let site = request.headers["sec-fetch-site"]?.lowercased(), site != "same-origin" {
			return jsonHTTPResponse(403, ["ok": false, "error": "不允许从别的网页调用。"])
		}
		guard panelTokenIsValid(request.headers["x-siri-token"]) else {
			return jsonHTTPResponse(401, ["ok": false, "error": "链接已过期，请回到设置里重新打开。"])
		}
		let object: [String: Any]
		if request.body.isEmpty {
			object = [:]
		} else {
			guard let parsed = try? JSONSerialization.jsonObject(with: request.body) as? [String: Any] else {
				return jsonHTTPResponse(400, ["ok": false, "error": "提交的内容不是 JSON 对象。"])
			}
			object = parsed
		}
		let action = object["action"] as? String ?? "state"
		guard let info = HarnessBridge.discover() else {
			if action == "backend" { return jsonHTTPResponse(200, ["ok": false, "error": "还没发现 DeepSeek Harness 的 SiriAIUltra 桥接插件。"]) }
			return jsonHTTPResponse(200, ["ok": true, "available": false, "online": false])
		}
		switch action {
		case "state":
			return jsonHTTPResponse(200, await HarnessBridge.liveStatus(info))
		case "backend":
			guard let backend = object["backend"] as? String, backend == "harness" || backend == "direct" else {
				return jsonHTTPResponse(400, ["ok": false, "error": "backend 只能是 harness 或 direct。"])
			}
			return jsonHTTPResponse(200, await HarnessBridge.switchBackend(info, to: backend))
		default:
			return jsonHTTPResponse(400, ["ok": false, "error": "未知的连接操作。"])
		}
	}

	/// 在 web-api.mjs 里，`view.harness` 是控制面板看见的「连接」状态。
	/// 通过本次 JS 调用的只读 store override 传入，不把插件的 bearer token 交给页面。
	private func harnessSnapshotOverrides() async -> [String: String] {
		guard let info = HarnessBridge.discover() else {
			return ["SiriAIUltraHarnessStatus": "{\"ok\":true,\"available\":false,\"online\":false}"]
		}
		let status = await HarnessBridge.liveStatus(info)
		guard let data = try? JSONSerialization.data(withJSONObject: status),
			  let text = String(data: data, encoding: .utf8) else { return [:] }
		return ["SiriAIUltraHarnessStatus": text]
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
		updated.insert(contentsOf: "<script nonce=\"\(nonce)\">\(retentionPanelScript)</script>\n", at: close.lowerBound)
		var headers = response.headers
		headers["Content-Length"] = String(updated.utf8.count)
		return HTTPResponse(status: response.status, headers: headers, body: Data(updated.utf8))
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
			if let harness = HarnessBridge.discover(), harness.backend == "harness", await HarnessBridge.isHealthy(harness) {
				logInfo("[harness] 使用 DeepSeek Harness 会话 \(harness.sessionId ?? "(尚未建立)")")
				if let overlay = HarnessBridge.settingsOverlay(harness, current: store.read("SiriAIUltraSettings")) {
					return await invoke("SiriAIUltra.request.js", timeout: 125, url: absolute, request: request, storeOverrides: ["SiriAIUltraSettings": overlay])
				}
				logError("[harness] 无法准备本地桥接设置，回退到已有模型设置")
			}
			logInfo("[local] request \(path)")
			return await invoke("SiriAIUltra.request.js", timeout: 125, url: absolute, request: request)
		}
		if host == Const.oauthHost, path == Const.accountPath {
			logInfo("[local] account \(path)")
			return await invoke("SiriAIUltra.account.js", timeout: 35, url: absolute, request: request)
		}
		if host == Const.oauthHost, path == retentionEndpointPath {
			logInfo("[local] settings-retention")
			return handleKeyRetentionAPI(request)
		}
		if host == Const.oauthHost, path == harnessConnectionAPIPath {
			logInfo("[local] harness-connection")
			return await handleHarnessConnectionAPI(request)
		}
		if host == Const.oauthHost, path == Const.entryPath || path.hasPrefix(Const.panelPath) {
			logInfo("[local] web \(path)")
			let overrides = path.hasPrefix(Const.panelPath + "api/") ? await harnessSnapshotOverrides() : [:]
			let response = await invoke("SiriAIUltra.web.js", timeout: 75, url: absolute, request: request, storeOverrides: overrides)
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
