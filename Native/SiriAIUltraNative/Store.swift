import Foundation

/// 和 siri-llm 的 `$persistentStore` 兼容的文件存储：一个键一个文件，值保持字符串。
final class KeyValueStore {
	let dir: String

	init(_ dir: String) {
		self.dir = dir
		Self.migrateLegacyKeys(in: dir)
	}

	/// One-time read-side migration for files written by the previous brand name.
	private static let legacyKeyPrefix = "Siri" + "LLM"
	private static let currentKeyPrefix = "SiriAIUltra"

	private static func migrateLegacyKeys(in dir: String) {
		let manager = FileManager.default
		guard let names = try? manager.contentsOfDirectory(atPath: dir) else { return }
		for name in names where name.hasPrefix(legacyKeyPrefix) && name.hasSuffix(".dat") {
			let newName = currentKeyPrefix + String(name.dropFirst(legacyKeyPrefix.count))
			let source = dir + "/" + name
			let target = dir + "/" + newName
			guard !manager.fileExists(atPath: target), (try? manager.moveItem(atPath: source, toPath: target)) != nil else { continue }
			logInfo("[store] 已迁移旧品牌键名：\(name) → \(newName)")
		}
	}

	private func filePath(_ key: String) -> String {
		var allowed = CharacterSet.alphanumerics
		allowed.insert(charactersIn: "-_.!~*'()")
		let encoded = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
		return dir + "/" + encoded + ".dat"
	}

	func read(_ key: String) -> String? {
		return try? String(contentsOfFile: filePath(key), encoding: .utf8)
	}

	@discardableResult
	func write(_ value: String?, _ key: String) -> Bool {
		if value == nil { return remove(key) }
		do {
			try ensureDirectory(dir, mode: 0o700)
			let target = filePath(key)
			let temp = target + ".\(getpid()).tmp"
			try Data((value ?? "").utf8).write(to: URL(fileURLWithPath: temp), options: [.atomic])
			try setMode(temp, 0o600)
			if FileManager.default.fileExists(atPath: target) {
				_ = try FileManager.default.replaceItemAt(URL(fileURLWithPath: target), withItemAt: URL(fileURLWithPath: temp))
			} else {
				try FileManager.default.moveItem(atPath: temp, toPath: target)
			}
			return true
		} catch {
			return false
		}
	}

	@discardableResult
	func remove(_ key: String) -> Bool {
		do {
			try FileManager.default.removeItem(atPath: filePath(key))
			return true
		} catch {
			return (error as NSError).code == NSFileNoSuchFileError
		}
	}
}

/// 把 `SiriAIUltraSettings` 里的设置合并写入。给 CLI `--provider` 之类的便捷参数用。
func seedSettings(_ layout: Layout, _ settings: [String: String]) {
	guard !settings.isEmpty else { return }
	let store = KeyValueStore(layout.storeDir)
	var current: [String: String] = [:]
	if let data = store.read("SiriAIUltraSettings")?.data(using: .utf8),
	   let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
		for (key, value) in object { if let text = value as? String { current[key] = text } }
	}
	for (key, value) in settings { current[key] = value }
	if let data = try? JSONSerialization.data(withJSONObject: current, options: []),
	   let text = String(data: data, encoding: .utf8) {
		store.write(text, "SiriAIUltraSettings")
	}
}

/// 卸载时保留模型设置 / API 密钥的独立小仓库，不跟着 app 目录一起删。
/// 路径是 /Library/Application Support/SiriAIUltra.settings/。
func settingsVaultDirectory(_ layout: Layout) -> String {
	return layout.root + ".settings"
}

private let keepSettingsPreferenceKey = "KeepSettingsOnUninstall"

/// 控制面板开关：卸载时是否保留已保存的模型设置和 API 密钥。默认开启。
func shouldKeepSettingsOnUninstall(_ layout: Layout) -> Bool {
	let vault = KeyValueStore(settingsVaultDirectory(layout))
	guard let value = vault.read(keepSettingsPreferenceKey) else { return true }
	return value == "1" || value.lowercased() == "true"
}

@discardableResult
func setKeepSettingsOnUninstall(_ layout: Layout, _ keep: Bool) -> Bool {
	let vault = KeyValueStore(settingsVaultDirectory(layout))
	let wrote = vault.write(keep ? "1" : "0", keepSettingsPreferenceKey)
	if wrote && !keep {
		// 关掉开关后，下一次卸载不应留有可恢复的旧副本。
		vault.remove("SiriAIUltraSettings")
	}
	return wrote
}

/// 卸载前把 SiriAIUltraSettings 保存到 vault。
/// 只有存在保存过的设置时才写；没有设置就什么都不做。
@discardableResult
func preserveSettingsForReinstall(_ layout: Layout) -> Bool {
	guard shouldKeepSettingsOnUninstall(layout) else { return false }
	let store = KeyValueStore(layout.storeDir)
	guard let settings = store.read("SiriAIUltraSettings"), !settings.isEmpty else { return false }
	let vault = KeyValueStore(settingsVaultDirectory(layout))
	return vault.write(settings, "SiriAIUltraSettings")
}

/// 安装时把上次卸载保全的设置读回来。读成功后只删掉 SiriAIUltraSettings 文件，
/// 让正常的 store 成为唯一副本；设置是否保留的开关本身留在 vault 里。
@discardableResult
func restoreSettingsFromVault(_ layout: Layout) -> Bool {
	guard shouldKeepSettingsOnUninstall(layout) else { return false }
	let store = KeyValueStore(layout.storeDir)
	if store.read("SiriAIUltraSettings") != nil { return false }
	let vault = KeyValueStore(settingsVaultDirectory(layout))
	guard let settings = vault.read("SiriAIUltraSettings"), !settings.isEmpty,
		  let data = settings.data(using: .utf8),
		  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
		  !object.isEmpty,
		  store.write(settings, "SiriAIUltraSettings") else { return false }
	vault.remove("SiriAIUltraSettings")
	return true
}

func removeSettingsVault(_ layout: Layout) {
	try? FileManager.default.removeItem(atPath: settingsVaultDirectory(layout))
}
