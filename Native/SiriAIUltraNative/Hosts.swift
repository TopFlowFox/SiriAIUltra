import Foundation

func hasManagedHostsBlock(_ text: String) -> Bool {
	return text.split(separator: "\n", omittingEmptySubsequences: false).contains {
		$0.trimmingCharacters(in: .whitespacesAndNewlines) == Const.hostsStart
	}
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
