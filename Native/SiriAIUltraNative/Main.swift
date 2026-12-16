import Foundation
import Darwin

private let helpText = """
SiriAIUltra \(Const.version)（Swift 原生版）
不依赖 Node.js 或任何第三方代理客户端的 macOS Siri 本地模型网关。

用法：
  SiriAIUltraNative install [选项]
      --resources <dir>      siri-llm dist 目录（默认向上/向下找 第三方源码/siri-llm/dist）
      --no-open              安装成功后不自动打开控制面板
      --provider <grok|claude|openai|gemini|deepseek|relay>
      --api-key <key>        配合 --provider；relay 时写 RelayKey
      --model <name>         配合 --provider；relay 时写 RelayModel
      --base-url <url>       relay 的地址
      --api-format <openai|anthropic>
      --set NAME=VALUE       直接写 siri-llm 的设置（可重复）
  SiriAIUltraNative status
  SiriAIUltraNative restore [--purge-settings]
      默认保留已保存的模型设置/密钥，重新安装后自动恢复；
      --purge-settings 连这份保留的设置也一起删掉。
  SiriAIUltraNative logs [行数]
  SiriAIUltraNative open
  SiriAIUltraNative daemon [--port <n>]
  SiriAIUltraNative version | help

安装/还原会自动通过 sudo 重新执行，需要终端和 Mac 管理员授权。
设置面板：\(Const.panelURL)
"""

struct ParsedOptions {
	var positional: [String] = []
	var values: [String: String] = [:]
	var sets: [String] = []
	var flags: Set<String> = []
}

func parseOptions(_ argv: [String]) -> ParsedOptions {
	var parsed = ParsedOptions()
	var index = 0
	while index < argv.count {
		let item = argv[index]
		index += 1
		if item == "--" {
			parsed.positional.append(contentsOf: argv[index...])
			break
		}
		guard item.hasPrefix("--") else {
			parsed.positional.append(item)
			continue
		}
		var name = String(item.dropFirst(2))
		let parts = name.split(separator: "=", maxSplits: 1).map(String.init)
		name = parts[0]
		let hasInline = parts.count == 2
		let inlineValue = hasInline ? parts[1] : nil
		if ["help", "no-start", "purge-settings", "no-open"].contains(name) && !hasInline {
			parsed.flags.insert(name)
			continue
		}
		let value: String
		if let inlineValue = inlineValue {
			value = inlineValue
		} else if index < argv.count && !argv[index].hasPrefix("--") {
			value = argv[index]
			index += 1
		} else {
			parsed.flags.insert(name)
			continue
		}
		if name == "set" { parsed.sets.append(value) }
		else { parsed.values[name] = value }
	}
	return parsed
}

func ensureAdminOrReexec() throws {
	if isRoot() { return }
	guard isatty(STDIN_FILENO) != 0 else {
		throw ToolError.message("需要管理员权限，请在终端中运行此命令并按提示输入 Mac 登录密码。")
	}
	logError("SiriAIUltra 需要管理员权限：接下来可能在终端要求输入 Mac 登录密码，并弹出系统证书信任授权框（都允许即可）。")
	// 用 execv 直接把自己换成 sudo，保持同一个控制终端。不能用 Process：
	// Process 里套 sudo 时受终端状态影响，密码会回显且读不到正确输入。
	// argv[0] 必须是 "sudo"：sudo 会把 argv[1] 当作要执行的命令。若把
	// 自身路径放在 argv[0]，它会去 PATH 里执行名为 install 的系统命令。
	let arguments = ["sudo", currentExecutablePath()] + Array(CommandLine.arguments.dropFirst())
	var pointers: [UnsafeMutablePointer<CChar>?] = arguments.map { strdup($0) }
	pointers.append(nil)
	var failure: Int32 = 0
	pointers.withUnsafeMutableBufferPointer { buffer in
		execv("/usr/bin/sudo", buffer.baseAddress)
		failure = errno
	}
	throw ToolError.message("无法以管理员权限重新执行：\(String(cString: strerror(failure)))")
}

private let providerArgs = [
	"grok": "Grok",
	"claude": "Claude",
	"openai": "OpenAI",
	"gemini": "Gemini",
	"deepseek": "DeepSeek",
]

func settingsFromOptions(_ options: ParsedOptions) throws -> [String: String] {
	var settings: [String: String] = [:]
	var provider = options.values["provider"]?.lowercased() ?? ""
	if !provider.isEmpty {
		switch provider {
		case "xai": provider = "grok"
		case "anthropic": provider = "claude"
		case "gpt", "chatgpt": provider = "openai"
		default: break
		}
		settings["Provider"] = provider
		if let arg = providerArgs[provider] {
			if options.values["api-key"] != nil { settings[arg + "Key"] = options.values["api-key"]! }
			if options.values["model"] != nil { settings[arg + "Model"] = options.values["model"]! }
			if options.values["base-url"] != nil { throw ToolError.message("内置服务商的地址是固定的；自定义地址请用 --provider relay") }
		} else if provider == "relay" {
			if let value = options.values["base-url"] { settings["RelayURL"] = value }
			if let value = options.values["api-key"] { settings["RelayKey"] = value }
			if let value = options.values["model"] { settings["RelayModel"] = value }
			if let value = options.values["api-format"] { settings["RelayFormat"] = value.lowercased() }
		} else {
			throw ToolError.message("不认识的 provider：\(provider)")
		}
	} else if ["api-key", "model", "base-url", "api-format"].contains(where: { options.values[$0] != nil }) {
		throw ToolError.message("--api-key、--model、--base-url、--api-format 需要和 --provider 一起使用")
	}
	for item in options.sets {
		guard let index = item.firstIndex(of: "=") else { throw ToolError.message("--set 的格式是 --set NAME=VALUE") }
		settings[String(item[..<index])] = String(item[item.index(after: index)...])
	}
	return settings
}

private func printInstallSummary() {
	print("""

	SiriAIUltra 原生版已安装并启动。
	设置面板：\(Const.panelURL)
	如果还没有配置模型，请在上面的面板里选择服务商、填密钥、点测试并保存。
	一键还原：siriaiultra restore
	日志：sudo /usr/local/bin/siriaiultra logs
	""")
}

 /// 安装成功后用默认浏览器打开一次控制面板。
 /// sudo 之后进程是 root，直接在 root 会话里 open 不一定落到当前桌面，所以用
 /// launchctl asuser 切到控制台用户的 GUI 会话再调 /usr/bin/open。
private func openControlPanelAfterInstall() {
	let url = Const.panelURL
	if geteuid() == 0 {
		var uid: String?
		if let stats = try? runProcess("/usr/bin/stat", ["-f", "%Su", "/dev/console"], allowFailure: true),
		   stats.status == 0 {
			let user = stats.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
			if !user.isEmpty, user != "root",
			   let idResult = try? runProcess("/usr/bin/id", ["-u", user], allowFailure: true),
			   idResult.status == 0 {
				uid = idResult.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
			}
		}
		if uid == nil, let envUID = ProcessInfo.processInfo.environment["SUDO_UID"], envUID != "0" {
			uid = envUID
		}
		if let uid = uid,
		   let result = try? runProcess("/bin/launchctl", ["asuser", uid, "/usr/bin/open", url], allowFailure: true),
		   result.status == 0 {
			logInfo("[panel] 已在默认浏览器打开控制面板")
			return
		}
	}
	do {
		let result = try runProcess("/usr/bin/open", [url], allowFailure: true)
		if result.status == 0 {
			logInfo("[panel] 已在默认浏览器打开控制面板")
		} else {
			logError("[panel] 自动打开控制面板失败，请手动打开：\(url)")
		}
	} catch {
		logError("[panel] 自动打开控制面板失败，请手动打开：\(url)")
	}
}

func runCLI() async {
	var args = Array(CommandLine.arguments.dropFirst())
	let command: String
	if let first = args.first, !first.hasPrefix("-") {
		command = first
		args.removeFirst()
	} else {
		command = "help"
	}

	do {
		switch command {
		case "help", "--help", "-h":
			print(helpText)
		case "version":
			print(Const.version)
		case "install":
			let options = parseOptions(args)
			if options.flags.contains("help") { print(helpText); return }
			let settings = try settingsFromOptions(options)
			try ensureAdminOrReexec()
			let outcome = try await install(settings: settings, resources: options.values["resources"])
			logInfo("[install] 安装完成（版本 \(outcome.version)，\(outcome.certs.created ? "新建证书" : "复用证书")）")
			printInstallSummary()
			if !options.flags.contains("no-open") {
				openControlPanelAfterInstall()
			}
		case "restore":
			let options = parseOptions(args)
			if options.flags.contains("help") { print("用法：SiriAIUltraNative restore [--purge-settings]\n停止服务并恢复安装前的 hosts、证书信任、自启项和命令。默认保留已保存的模型设置/密钥；加 --purge-settings 会连它一起删除。"); return }
			try ensureAdminOrReexec()
			let purge = options.flags.contains("purge-settings")
			_ = try await restore(purgeSettings: purge)
			if purge {
				print("还原完成，已同时清除保留的模型设置和密钥。")
			} else if shouldKeepSettingsOnUninstall(defaultLayout) {
				print("还原完成。保存的模型设置和密钥已保留，重新安装时会自动恢复；要彻底清除请用 restore --purge-settings。")
			} else {
				print("还原完成。控制面板的“卸载后保留设置与密钥”已关闭，模型设置和密钥没有保留。")
			}
		case "status":
			let options = parseOptions(args)
			if options.flags.contains("help") { print("用法：SiriAIUltraNative status\n查看安装、hosts 和 launchd 服务状态。"); return }
			let manifest = readManifest()
			let hosts = try readText(defaultLayout.hostsFile)
			print("\(Const.productName) \(Const.version)")
			print("安装状态：\(manifest == nil ? "未安装" : "已安装")")
			if let manifest = manifest {
				print("安装版本：\(manifest.version ?? "未知")")
				print("安装时间：\(manifest.installedAt ?? "未知")")
				print("运行副本：\(manifest.systemRoot ?? defaultLayout.root)/app")
				print("运行时：\(manifest.runtime ?? "swift")")
			}
			print("服务状态：\(serviceStateText())")
			print("hosts 接管：\(hasManagedHostsBlock(hosts) ? "已写入" : "未写入")")
			print("设置面板：\(Const.panelURL)")
			if manifest != nil { print("还原：siriaiultra restore") }
		case "logs":
			let options = parseOptions(args)
			let lines = min(2000, max(1, Int(options.positional.first ?? "80") ?? 80))
			let manifest = readManifest()
			let file = manifest?.daemonLog ?? defaultLayout.daemonLog
			do {
				let text = try String(contentsOfFile: file, encoding: .utf8)
				let rows = text.components(separatedBy: "\n")
				print(rows.suffix(lines).joined(separator: "\n"))
			} catch let error as NSError where error.code == NSFileReadNoPermissionError {
				throw ToolError.message("读取日志需要管理员权限：sudo /usr/local/bin/siriaiultra logs")
			} catch let error as NSError where error.code == NSFileReadNoSuchFileError {
				print("还没有日志文件（服务可能没有启动过）。")
			}
		case "open":
			_ = try runProcess("/usr/bin/open", [Const.panelURL])
		case "daemon":
			if !isRoot() { throw ToolError.message("daemon 必须以 root 运行（正常使用时由 launchd 启动）") }
			let options = parseOptions(args)
			var port: UInt16 = 443
			if let text = options.values["port"], let value = UInt16(text) { port = value }
			let resources = try resolveResourcesDir(explicit: options.values["resources"])
			let daemon = SiriAIUltraDaemon(layout: defaultLayout, resourcesDir: resources, port: port)
			try await daemon.run()
		default:
			throw ToolError.message("不认识的命令：\(command)。运行 help 查看用法。")
		}
	} catch {
		fail(error.localizedDescription)
	}
}

@main
struct SiriAIUltraNativeMain {
	static func main() async {
		await runCLI()
	}
}
