import Foundation
import Network

struct Manifest: Codable {
	var product: String?
	var version: String?
	var installedAt: String?
	var systemRoot: String?
	var hosts: [String]?
	var caSha1: String?
	var serverSha1: String?
	var runtime: String?
	var daemonLog: String?
}

func readManifest(_ layout: Layout = defaultLayout) -> Manifest? {
	guard let data = try? Data(contentsOf: URL(fileURLWithPath: layout.manifestPath)),
		  let value = try? JSONDecoder().decode(Manifest.self, from: data) else { return nil }
	return value
}

private func writeManifest(_ layout: Layout, _ value: Manifest) throws {
	let encoder = JSONEncoder()
	encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
	let data = try encoder.encode(value)
	try data.write(to: URL(fileURLWithPath: layout.manifestPath), options: .atomic)
	try setMode(layout.manifestPath, 0o644)
}

private func xmlEscape(_ value: String) -> String {
	return value
		.replacingOccurrences(of: "&", with: "&amp;")
		.replacingOccurrences(of: "<", with: "&lt;")
		.replacingOccurrences(of: ">", with: "&gt;")
		.replacingOccurrences(of: "\"", with: "&quot;")
}

private func writeLaunchdPlist(_ layout: Layout) throws {
	try ensureDirectory(layout.launchdDir, mode: 0o755)
	try ensureDirectory(layout.logDir, mode: 0o755)
	let plist = """
	<?xml version="1.0" encoding="UTF-8"?>
	<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
	<plist version="1.0">
	<dict>
		<key>Label</key>
		<string>\(Const.daemonLabel)</string>
		<key>ProgramArguments</key>
		<array>
			<string>\(xmlEscape(layout.binaryPath))</string>
			<string>daemon</string>
		</array>
		<key>WorkingDirectory</key>
		<string>\(xmlEscape(layout.appDir))</string>
		<key>EnvironmentVariables</key>
		<dict>
			<key>SIRIAIULTRA_RESOURCES</key>
			<string>\(xmlEscape(layout.resourcesDir))</string>
		</dict>
		<key>RunAtLoad</key>
		<true/>
		<key>KeepAlive</key>
		<true/>
		<key>ThrottleInterval</key>
		<integer>10</integer>
		<key>ProcessType</key>
		<string>Standard</string>
		<key>StandardOutPath</key>
		<string>\(xmlEscape(layout.daemonLog))</string>
		<key>StandardErrorPath</key>
		<string>\(xmlEscape(layout.daemonErrLog))</string>
	</dict>
	</plist>
	"""
	try writeReplacing(layout.launchdPlist, Data(plist.utf8), mode: 0o644)
}

private func writeReplacing(_ path: String, _ data: Data, mode: Int) throws {
	let parent = URL(fileURLWithPath: path).deletingLastPathComponent().path
	let temp = parent + "/.tmp-" + UUID().uuidString
	try data.write(to: URL(fileURLWithPath: temp))
	try setMode(temp, mode)
	if FileManager.default.fileExists(atPath: path) {
		_ = try FileManager.default.replaceItemAt(URL(fileURLWithPath: path), withItemAt: URL(fileURLWithPath: temp))
	} else {
		try FileManager.default.moveItem(atPath: temp, toPath: path)
	}
}

func currentExecutablePath() -> String {
	let raw = CommandLine.arguments.first ?? "SiriAIUltraNative"
	let url: URL
	if raw.hasPrefix("/") {
		url = URL(fileURLWithPath: raw)
	} else {
		url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(raw)
	}
	return url.resolvingSymlinksInPath().path
}

func resolveResourcesDir(explicit: String?) throws -> String {
	var candidates: [String] = []
	if let explicit = explicit { candidates.append(explicit) }
	if let env = ProcessInfo.processInfo.environment["SIRIAIULTRA_RESOURCES"] { candidates.append(env) }
	candidates.append(URL(fileURLWithPath: currentExecutablePath()).deletingLastPathComponent().path + "/resources")
	candidates.append(FileManager.default.currentDirectoryPath + "/Core/dist")
	var anchor = URL(fileURLWithPath: currentExecutablePath()).deletingLastPathComponent()
	for _ in 0..<5 {
		let candidate = anchor.appendingPathComponent("Core/dist").path
		candidates.append(candidate)
		anchor = anchor.deletingLastPathComponent()
	}
	for candidate in candidates {
		let path = candidate.hasPrefix("/") ? candidate : FileManager.default.currentDirectoryPath + "/" + candidate
		let needed = Const.bundleNames.allSatisfy { FileManager.default.fileExists(atPath: path + "/" + $0) }
		if needed { return URL(fileURLWithPath: path).standardizedFileURL.path }
	}
	throw ToolError.message("找不到 siri-llm 的运行时资源。请用 --resources 指向项目的 Core/dist 目录")
}

private func findOurSystemCertificates() -> [String] {
	let result = try? runProcess("/usr/bin/security", ["find-certificate", "-a", "-Z", "-c", Const.caCommonName, "/Library/Keychains/System.keychain"], allowFailure: true)
	guard let text = result?.stdout else { return [] }
	var values: [String] = []
	for line in text.split(separator: "\n") {
		let trimmed = line.trimmingCharacters(in: .whitespaces)
		if trimmed.hasPrefix("SHA-1 hash:") {
			values.append(String(trimmed.dropFirst("SHA-1 hash:".count)).trimmingCharacters(in: .whitespaces).lowercased())
		}
	}
	return values
}

private func addTrust(_ caCert: String) throws {
	_ = try runProcess("/usr/bin/security", ["add-trusted-cert", "-d", "-r", "trustRoot", "-p", "ssl", "-k", "/Library/Keychains/System.keychain", caCert])
}

private func verifySystemTrust(_ serverCert: String, host: String) -> Bool {
	let result = try? runProcess("/usr/bin/security", ["verify-cert", "-c", serverCert, "-p", "ssl", "-s", host, "-L", "-q", "-k", "/Library/Keychains/System.keychain"], allowFailure: true)
	return result?.status == 0
}

private func removeTrust(caSha1: String?, caCertPath: String?) {
	var fingerprints = Set<String>()
	if let sha = caSha1?.lowercased() { fingerprints.insert(sha) }
	for value in findOurSystemCertificates() { fingerprints.insert(value) }
	if let path = caCertPath, FileManager.default.fileExists(atPath: path) {
		_ = try? runProcess("/usr/bin/security", ["remove-trusted-cert", "-d", path], allowFailure: true)
	}
	for value in fingerprints {
		_ = try? runProcess("/usr/bin/security", ["delete-certificate", "-t", "-Z", value, "/Library/Keychains/System.keychain"], allowFailure: true)
	}
}

private func bootoutService() {
	_ = try? runProcess("/bin/launchctl", ["bootout", "system/" + Const.daemonLabel], allowFailure: true)
	_ = try? runProcess("/bin/launchctl", ["remove", Const.daemonLabel], allowFailure: true)
}

private func bootstrapService(_ plist: String) throws {
	_ = try? runProcess("/bin/launchctl", ["enable", "system/" + Const.daemonLabel], allowFailure: true)
	_ = try runProcess("/bin/launchctl", ["bootstrap", "system", plist])
}

func serviceStateText() -> String {
	guard let result = try? runProcess("/bin/launchctl", ["print", "system/" + Const.daemonLabel], allowFailure: true), result.status == 0 else {
		return "not-loaded"
	}
	var state = "loaded"
	var pid = ""
	for line in result.stdout.split(separator: "\n") {
		let text = line.trimmingCharacters(in: .whitespaces)
		if state == "loaded" && text.hasPrefix("state =") {
			state = text.replacingOccurrences(of: "state =", with: "").trimmingCharacters(in: .whitespaces)
		}
		if pid.isEmpty && text.hasPrefix("pid =") {
			pid = text.replacingOccurrences(of: "pid =", with: "").trimmingCharacters(in: .whitespaces)
		}
	}
	return state == "running" && !pid.isEmpty ? "running (pid \(pid))" : state
}

private func processListeningOn(_ port: Int) -> Bool {
	guard let result = try? runProcess("/usr/sbin/lsof", ["-nP", "-iTCP:\(port)", "-sTCP:LISTEN"], allowFailure: true) else { return false }
	return result.status == 0 && result.stdout.split(separator: "\n").dropFirst().contains { $0.contains(":\(port)") }
}

private func waitForPort(port: Int, timeout: TimeInterval) async -> Bool {
	let deadline = Date().addingTimeInterval(timeout)
	while Date() < deadline {
		if processListeningOn(port) { return true }
		try? await Task.sleep(nanoseconds: 250_000_000)
	}
	return processListeningOn(port)
}

private func waitForPortFree(port: Int, timeout: TimeInterval) async -> Bool {
	let deadline = Date().addingTimeInterval(timeout)
	while Date() < deadline {
		if !processListeningOn(port) { return true }
		try? await Task.sleep(nanoseconds: 250_000_000)
	}
	return !processListeningOn(port)
}

private func writeCliLauncher(_ layout: Layout) throws {
	let text = """
	#!/bin/sh
	# \(Const.cliMarker). Managed by SiriAIUltra install/restore.
	exec \(shellQuote(layout.binaryPath)) \"$@\"
	"""
	let url = URL(fileURLWithPath: layout.cliLink)
	try ensureDirectory(url.deletingLastPathComponent().path)
	if let attributes = try? FileManager.default.attributesOfItem(atPath: layout.cliLink) {
		let type = attributes[.type] as? FileAttributeType
		if type == .typeSymbolicLink {
			let destination = try FileManager.default.destinationOfSymbolicLink(atPath: layout.cliLink)
			let full = URL(fileURLWithPath: destination, relativeTo: url.deletingLastPathComponent()).standardized.path
			if full != layout.binaryPath { throw ToolError.message("\(layout.cliLink) 已指向其他位置") }
		} else {
			let old = (try? String(contentsOfFile: layout.cliLink, encoding: .utf8)) ?? ""
			if !old.contains(Const.cliMarker) { throw ToolError.message("\(layout.cliLink) 已存在，且不是 SiriAIUltra 创建的命令") }
		}
	}
	try writeReplacing(layout.cliLink, Data(text.utf8), mode: 0o755)
}

private func removeCliLauncher(_ layout: Layout) -> Bool {
	guard let attributes = try? FileManager.default.attributesOfItem(atPath: layout.cliLink) else { return false }
	let type = attributes[.type] as? FileAttributeType
	if type == .typeSymbolicLink {
		guard let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: layout.cliLink) else { return false }
		let full = URL(fileURLWithPath: destination, relativeTo: URL(fileURLWithPath: layout.cliLink).deletingLastPathComponent()).standardized.path
		if full == layout.binaryPath {
			try? FileManager.default.removeItem(atPath: layout.cliLink)
			return true
		}
		return false
	}
	if let text = try? String(contentsOfFile: layout.cliLink, encoding: .utf8), text.contains(Const.cliMarker) {
		try? FileManager.default.removeItem(atPath: layout.cliLink)
		return true
	}
	return false
}

private func copyResources(_ resourcesDir: String, to dest: String) throws {
	try ensureDirectory(dest, mode: 0o755)
	for name in Const.bundleNames {
		let source = resourcesDir + "/" + name
		guard FileManager.default.fileExists(atPath: source) else { throw ToolError.message("资源缺失：\(source)") }
		let target = dest + "/" + name
		let data = try Data(contentsOf: URL(fileURLWithPath: source))
		try writeReplacing(target, data, mode: 0o644)
	}
}

struct InstallOutcome {
	let version: String
	let certs: CertInfo
}

func install(_ layout: Layout = defaultLayout, settings: [String: String] = [:], resources: String? = nil) async throws -> InstallOutcome {
	if !isRoot() { throw ToolError.message("安装需要管理员权限") }
	let fm = FileManager.default
	let resourcesDir = try resolveResourcesDir(explicit: resources)
	let previous = readManifest(layout)
	let hostsBefore = try readText(layout.hostsFile)

	do {
		try ensureDirectory(layout.root, mode: 0o755)
		try ensureDirectory(layout.varDir, mode: 0o700)
		try ensureDirectory(layout.storeDir, mode: 0o700)
		try ensureDirectory(layout.certDir, mode: 0o700)
		try ensureDirectory(layout.logDir, mode: 0o755)
		bootoutService()
		guard await waitForPortFree(port: 443, timeout: 6) else { throw ToolError.message("443 端口被其他程序占用") }

		if !fm.fileExists(atPath: layout.originalHostsPath) {
			let original = hasManagedHostsBlock(hostsBefore) ? try removeManagedHostsBlock(hostsBefore) : hostsBefore
			try Data(original.utf8).write(to: URL(fileURLWithPath: layout.originalHostsPath), options: .atomic)
			try setMode(layout.originalHostsPath, 0o600)
		}

		// 把资源先读进内存，避免当安装源就是 appDir 时清目录把源删掉。
		let loaded = try Const.bundleNames.map { name -> (String, Data) in
			let path = resourcesDir + "/" + name
			guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
				throw ToolError.message("找不到资源：\(path)")
			}
			return (name, data)
		}

		let selfPath = currentExecutablePath()
		if selfPath != layout.binaryPath {
			if fm.fileExists(atPath: layout.appDir) { try fm.removeItem(atPath: layout.appDir) }
			try ensureDirectory(layout.appDir, mode: 0o755)
			try fm.copyItem(atPath: selfPath, toPath: layout.binaryPath)
			try setMode(layout.binaryPath, 0o755)
		} else {
			try ensureDirectory(layout.appDir, mode: 0o755)
		}
		try ensureDirectory(layout.resourcesDir, mode: 0o755)
		let expectedResourceNames = Set(loaded.map { $0.0 })
		if let existingResources = try? fm.contentsOfDirectory(atPath: layout.resourcesDir) {
			for name in existingResources where name.hasSuffix(".js") && !expectedResourceNames.contains(name) {
				try? fm.removeItem(atPath: layout.resourcesDir + "/" + name)
			}
		}
		for (name, data) in loaded {
			try writeReplacing(layout.resourcesDir + "/" + name, data, mode: 0o644)
		}

		let certs: CertInfo
		if let existing = inspectCertificates(layout) {
			try exportIdentityP12(layout)
			if verifySystemTrust(existing.serverCert, host: Const.siriHost) {
				certs = existing
			} else {
				try addTrust(existing.caCert)
				guard verifySystemTrust(existing.serverCert, host: Const.siriHost) else {
					throw ToolError.message("已经把本地 CA 加入系统钥匙串，但系统仍不信任它")
				}
				certs = existing
			}
		} else {
			let oldCaPath = layout.certDir + "/ca.pem"
			let oldSha = (try? sha1Fingerprint(certPath: oldCaPath))
			if fm.fileExists(atPath: oldCaPath) {
				removeTrust(caSha1: oldSha, caCertPath: oldCaPath)
			}
			certs = try ensureCertificates(layout)
			try addTrust(certs.caCert)
			guard verifySystemTrust(certs.serverCert, host: Const.siriHost) else {
				throw ToolError.message("已经把本地 CA 加入系统钥匙串，但系统仍不信任它")
			}
		}

		try writeTextPreservingFile(layout.hostsFile, try applyManagedHostsBlock(hostsBefore))
		flushDNS()
		if restoreSettingsFromVault(layout) {
			logInfo("[settings] 已从上次卸载保留的备份加载 SiriAIUltraSettings")
		}
		seedSettings(layout, settings)
		try writeLaunchdPlist(layout)
		try bootstrapService(layout.launchdPlist)
		guard await waitForPort(port: 443, timeout: 15) else {
			throw ToolError.message("服务启动失败，请查看 \(layout.daemonErrLog)")
		}
		try writeCliLauncher(layout)
		let iso = ISO8601DateFormatter().string(from: Date())
		try writeManifest(layout, Manifest(
			product: Const.productName, version: Const.version, installedAt: iso,
			systemRoot: layout.root, hosts: Const.managedHosts, caSha1: certs.caSha1,
			serverSha1: certs.serverSha1, runtime: "swift", daemonLog: layout.daemonLog
		))
		return InstallOutcome(version: Const.version, certs: certs)
	} catch {
		logError("[install] 失败：\(error.localizedDescription)")
		logError("[install] 正在回滚这次安装造成的系统改动…")
		do { _ = try await restore(layout: layout, quiet: false) } catch { logError("[install] 回滚失败：\(error.localizedDescription)") }
		throw error
	}
}

func restore(layout: Layout = defaultLayout, quiet: Bool = false, purgeSettings: Bool = false) async throws -> [String] {
	if !isRoot() { throw ToolError.message("还原需要管理员权限") }
	var notes: [String] = []
	let manifest = readManifest(layout)
	bootoutService()
	try? await Task.sleep(nanoseconds: 400_000_000)
	if FileManager.default.fileExists(atPath: layout.launchdPlist) {
		try? FileManager.default.removeItem(atPath: layout.launchdPlist)
		notes.append("已移除 launchd 自启项")
	}
	if purgeSettings {
		removeSettingsVault(layout)
		notes.append("已清除卸载后保留的模型设置和密钥")
	} else if !shouldKeepSettingsOnUninstall(layout) {
		notes.append("控制面板的“卸载后保留密钥”已关闭：卸载时不保留模型设置和密钥")
	} else if preserveSettingsForReinstall(layout) {
		notes.append("已保留保存的模型设置和密钥（重新安装会自动恢复）")
	}
	do {
		let current = try readText(layout.hostsFile)
		if FileManager.default.fileExists(atPath: layout.originalHostsPath) {
			let original = try String(contentsOfFile: layout.originalHostsPath, encoding: .utf8)
			let installed = try applyManagedHostsBlock(original, hosts: manifest?.hosts ?? Const.managedHosts)
			if current == installed {
				try writeTextPreservingFile(layout.hostsFile, original)
				notes.append("已恢复原始 hosts")
			} else if hasManagedHostsBlock(current) {
				try writeTextPreservingFile(layout.hostsFile, try removeManagedHostsBlock(current))
				notes.append("已移除 hosts 中的 SiriAIUltra 托管块（保留后来新增的其他内容）")
			}
		} else if hasManagedHostsBlock(current) {
			try writeTextPreservingFile(layout.hostsFile, try removeManagedHostsBlock(current))
			notes.append("已移除 hosts 中的 SiriAIUltra 托管块")
		}
		flushDNS()
	} catch {
		notes.append("hosts 恢复需要手动检查：\(error.localizedDescription)")
	}

	let caCertPath = layout.certDir + "/ca.pem"
	var caSha1 = manifest?.caSha1
	if caSha1 == nil, FileManager.default.fileExists(atPath: caCertPath) {
		caSha1 = try? sha1Fingerprint(certPath: caCertPath)
	}
	removeTrust(caSha1: caSha1, caCertPath: FileManager.default.fileExists(atPath: caCertPath) ? caCertPath : nil)
	notes.append("已移除 SiriAIUltra 本地 CA 的信任和证书（如有）")
	if removeCliLauncher(layout) { notes.append("已移除 /usr/local/bin/siriaiultra 命令") }
	if FileManager.default.fileExists(atPath: layout.root) {
		try? FileManager.default.removeItem(atPath: layout.root)
		notes.append("已删除应用副本、本地状态和日志")
	}
	flushDNS()
	if !quiet { for note in notes { logInfo("[restore] \(note)") } }
	return notes
}
