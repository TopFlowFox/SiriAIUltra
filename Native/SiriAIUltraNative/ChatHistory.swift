import Foundation

struct PanelChatMessage {
	let role: String
	let text: String
}

struct PanelChatRecord {
	let id: String
	let lastAt: Date?
	let messages: [PanelChatMessage]
}

private func htmlEscape(_ value: String) -> String {
	return value
		.replacingOccurrences(of: "&", with: "&amp;")
		.replacingOccurrences(of: "<", with: "&lt;")
		.replacingOccurrences(of: ">", with: "&gt;")
		.replacingOccurrences(of: "\"", with: "&quot;")
		.replacingOccurrences(of: "'", with: "&#39;")
}

/// 读 siri-llm 给追问用的本地会话记录（SiriLLMSessions）。
/// messages[].parts[] 里是文字或图片；图片只在页面显示占位符，不把 base64 塞进 HTML。
func loadPanelChatRecords(_ layout: Layout) -> [PanelChatRecord] {
	guard let raw = KeyValueStore(layout.storeDir).read("SiriLLMSessions"),
		  let data = raw.data(using: .utf8),
		  let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [] }
	var records: [PanelChatRecord] = []
	for (id, value) in root {
		guard let entry = value as? [String: Any],
			  let messages = entry["messages"] as? [[String: Any]] else { continue }
		var kept: [PanelChatMessage] = []
		for message in messages {
			let role = (message["role"] as? String) ?? ""
			let parts = (message["parts"] as? [[String: Any]]) ?? []
			var texts: [String] = []
			for part in parts {
				let type = (part["type"] as? String) ?? ""
				if type == "text" {
					if let text = part["text"] as? String, !text.isEmpty { texts.append(text) }
				} else if type == "image" {
					texts.append("[图片]")
				} else if let text = part["text"] as? String, !text.isEmpty {
					texts.append(text)
				}
			}
			if !texts.isEmpty { kept.append(PanelChatMessage(role: role, text: texts.joined(separator: "\n"))) }
		}
		if kept.isEmpty { continue }
		let time = (entry["t"] as? NSNumber)?.doubleValue
		records.append(PanelChatRecord(id: id, lastAt: time.map { Date(timeIntervalSince1970: $0 / 1000) }, messages: kept))
	}
	return records.sorted { ($0.lastAt ?? .distantPast) > ($1.lastAt ?? .distantPast) }
}

private let historyStyle = """
:root { color-scheme: light dark; font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", sans-serif; }
* { box-sizing: border-box; }
body { margin: 0; background: #eef2f6; color: #18202b; }
a { color: #1768d5; text-decoration: none; }
.wrap { width: min(940px, 100%); margin: 0 auto; padding: 28px 20px 56px; }
.back { display: inline-block; margin-bottom: 18px; font-size: 14px; }
h1 { margin: 0 0 6px; font-size: 28px; letter-spacing: -0.02em; }
.sub { margin: 0 0 22px; color: #6e7b8b; font-size: 13px; line-height: 1.6; }
.empty { padding: 34px 24px; text-align: center; background: rgba(255,255,255,.78); border: 1px solid rgba(120,140,160,.22); border-radius: 18px; color: #6e7b8b; line-height: 1.7; }
details.session { margin: 0 0 14px; background: rgba(255,255,255,.82); border: 1px solid rgba(120,140,160,.22); border-radius: 16px; overflow: hidden; }
summary { display: flex; align-items: center; gap: 12px; padding: 14px 18px; cursor: pointer; list-style: none; font-size: 14px; }
summary::-webkit-details-marker { display: none; }
summary::before { content: "›"; color: #8594a6; font-size: 20px; line-height: 1; transition: transform .15s; }
details[open] summary::before { transform: rotate(90deg); }
summary .when { font-weight: 600; }
summary .count { color: #7b8a9d; font-size: 12px; }
.messages { padding: 0 18px 16px; }
.msg { padding: 12px 0 0; }
.msg + .msg { margin-top: 12px; border-top: 1px solid rgba(120,140,160,.16); }
.who { margin-bottom: 5px; color: #6e7b8b; font-size: 12px; font-weight: 600; letter-spacing: .04em; }
.user .who { color: #1768d5; }
.assistant .who { color: #157a4f; }
.bubble { white-space: pre-wrap; overflow-wrap: anywhere; font-size: 14px; line-height: 1.65; }
.foot { margin-top: 22px; color: #7b8a9d; font-size: 12px; line-height: 1.7; }
@media (prefers-color-scheme: dark) {
  body { background: #0f131a; color: #e7edf5; }
  a { color: #72b5ff; }
  .sub, .count, .foot, .who { color: #95a3b5; }
  .empty, details.session { background: rgba(26,33,45,.86); border-color: rgba(150,170,200,.18); }
  .msg + .msg { border-color: rgba(150,170,200,.15); }
  .user .who { color: #72b5ff; }
  .assistant .who { color: #67d19a; }
}
"""

func renderChatHistoryPage(_ layout: Layout, token: String) -> String {
	let records = loadPanelChatRecords(layout)
	let tokenQuery = "?t=" + token
	let panelLink = "/siri-llm/" + tokenQuery
	let formatter = DateFormatter()
	formatter.locale = Locale(identifier: "zh_CN")
	formatter.dateFormat = "yyyy-MM-dd HH:mm"

	var sections = ""
	for (index, record) in records.enumerated() {
		let when = record.lastAt.map { formatter.string(from: $0) } ?? "时间未知"
		let userCount = record.messages.filter { $0.role == "user" }.count
		let assistantCount = record.messages.filter { $0.role == "assistant" }.count
		var messages = ""
		for message in record.messages {
			let isUser = message.role == "user"
			let who = isUser ? "发送" : (message.role == "assistant" ? "回复" : htmlEscape(message.role))
			let css = isUser ? "user" : (message.role == "assistant" ? "assistant" : "other")
			messages += "<div class=\"msg \(css)\"><div class=\"who\">\(who)</div><div class=\"bubble\">\(htmlEscape(message.text))</div></div>"
		}
		sections += """
		<details class="session"\(index == 0 ? " open" : "")>
		<summary><span class="when">\(htmlEscape(when))</span><span class="count">发送 \(userCount) 条 · 回复 \(assistantCount) 条</span></summary>
		<div class="messages">\(messages)</div>
		</details>
		"""
	}

	let content: String
	if records.isEmpty {
		content = "<div class=\"empty\">还没有聊天记录。<br>对 Siri 说「问千问……」之后，这里会显示发送和回复的内容。</div>"
	} else {
		content = sections
	}
	return """
	<!doctype html>
	<html lang="zh-CN">
	<head>
	<meta charset="utf-8">
	<meta name="viewport" content="width=device-width,initial-scale=1">
	<meta name="color-scheme" content="light dark">
	<meta name="referrer" content="no-referrer">
	<title>聊天记录 · Siri 大模型</title>
	<style>\(historyStyle)</style>
	</head>
	<body>
	<div class="wrap">
	<a class="back" href="\(htmlEscape(panelLink))">← 返回控制面板</a>
	<h1>聊天记录</h1>
	<p class="sub">这里显示 Siri 对话的发送与回复内容，来自本机会话存储，只保存在这台 Mac。</p>
	\(content)
	<p class="foot">这是 siri-llm 给追问用的最近对话：最多 6 段、每段最多 24 条消息，约 1 小时后不再用于追问。照片在这里显示为 [图片]。<br>写作、画图和视觉请求不写入这里。</p>
	</div>
	</body>
	</html>
	"""
}

func renderChatHistoryExpiredPage() -> String {
	return """
	<!doctype html>
	<html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="color-scheme" content="light dark"><title>链接已过期</title>
	<style>body{font-family:-apple-system,"PingFang SC",sans-serif;padding:42px;line-height:1.7;color:#445;background:#f3f5f8}@media(prefers-color-scheme:dark){body{background:#111722;color:#dce5f2}}h1{font-size:22px}</style></head>
	<body><h1>链接已过期</h1><p>回到 iOS 设置，点千问的「反馈与申诉」，会重新打开设置面板。</p></body></html>
	"""
}
