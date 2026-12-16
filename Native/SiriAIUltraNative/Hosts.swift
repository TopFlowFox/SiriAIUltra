import Foundation

func hasManagedHostsBlock(_ text: String) -> Bool {
	return text.split(separator: "\n", omittingEmptySubsequences: false).contains {
		$0.trimmingCharacters(in: .whitespacesAndNewlines) == Const.hostsStart
	}
}

/// 判断托管块是否还在，且三个主机映射没有缺行或被改掉。
func managedHostsBlockIsComplete(_ text: String) -> Bool {
	let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
	let startIndices = lines.indices.filter { lines[$0].trimmingCharacters(in: .whitespacesAndNewlines) == Const.hostsStart }
	guard startIndices.count == 1, let start = startIndices.first,
		  let end = lines.indices.first(where: { $0 > start && lines[$0].trimmingCharacters(in: .whitespacesAndNewlines) == Const.hostsEnd }) else {
		return false
	}
	let block = Set(lines[start...end].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) })
	return Const.managedHosts.allSatisfy { block.contains("127.0.0.1 \($0)") }
}

func removeManagedHostsBlock(_ text: String) throws -> String {
	let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
	guard let start = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines) == Const.hostsStart }) else {
		return text
	}
	guard let end = lines.indices.first(where: { $0 > start && lines[$0].trimmingCharacters(in: .whitespacesAndNewlines) == Const.hostsEnd }) else {
		throw ToolError.message("hosts 里的 SiriAIUltra 托管块不完整，请先检查 /etc/hosts")
	}
	var kept = lines
	kept.removeSubrange(start...end)
	while let last = kept.last, last.isEmpty { kept.removeLast() }
	return kept.joined(separator: "\n") + "\n"
}

func applyManagedHostsBlock(_ text: String, hosts: [String] = Const.managedHosts) throws -> String {
	let without = try removeManagedHostsBlock(text)
	var base = without
	while base.hasSuffix("\n") { base.removeLast() }
	let block = ([Const.hostsStart] + hosts.map { "127.0.0.1 \($0)" } + [Const.hostsEnd]).joined(separator: "\n")
	return (base.isEmpty ? "" : base + "\n\n") + block + "\n"
}

/// 防止其他 App 整份重写 /etc/hosts 时把 SiriAIUltra 的映射冲掉。
/// 每秒检查一次；连续两次发现块不完整才动手，避免撞上别人写文件写到一半的瞬间。
/// 只补回带标记块，其他 App 新增的 hosts 内容会原样保留。
final class HostsGuard {
	private let layout: Layout
	private let queue = DispatchQueue(label: "com.neartop.siriaiultra.hosts-guard")
	private var timer: DispatchSourceTimer?
	private var missingTicks = 0
	private var lastErrorLog = Date.distantPast

	init(layout: Layout) {
		self.layout = layout
	}

	func start() {
		let source = DispatchSource.makeTimerSource(queue: queue)
		source.schedule(deadline: .now() + 1, repeating: 1.0, leeway: .milliseconds(100))
		source.setEventHandler { [weak self] in self?.tick() }
		self.timer = source
		source.resume()
		logInfo("[hosts-guard] 已启用：会守护 /etc/hosts 里的 SiriAIUltra 托管块")
	}

	private func tick() {
		guard let current = try? readText(layout.hostsFile) else { return }
		if managedHostsBlockIsComplete(current) {
			missingTicks = 0
			return
		}
		missingTicks += 1
		guard missingTicks >= 2 else { return }
		do {
			let fixed = try applyManagedHostsBlock(current)
			if fixed != current {
				try writeTextPreservingFile(layout.hostsFile, fixed)
				flushDNS()
				logInfo("[hosts-guard] 检测到托管块被其他程序移除或改写，已重新补回并刷新 DNS")
			}
			missingTicks = 0
		} catch {
			if Date().timeIntervalSince(lastErrorLog) > 60 {
				logError("[hosts-guard] 补回 /etc/hosts 失败：\(error.localizedDescription)")
				lastErrorLog = Date()
			}
		}
	}
}
