import Foundation
import Darwin

struct ProcessResult {
	let status: Int32
	let stdout: String
	let stderr: String
}

enum ToolError: Error, LocalizedError {
	case failed(String)
	case message(String)
	var errorDescription: String? {
		switch self {
		case .failed(let text), .message(let text): return text
		}
	}
}

@discardableResult
func runProcess(_ executable: String, _ arguments: [String], allowFailure: Bool = false) throws -> ProcessResult {
	let process = Process()
	process.executableURL = URL(fileURLWithPath: executable)
	process.arguments = arguments
	let stdoutPipe = Pipe()
	let stderrPipe = Pipe()
	process.standardOutput = stdoutPipe
	process.standardError = stderrPipe
	try process.run()
	let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
	let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
	process.waitUntilExit()
	let status = process.terminationStatus
	if status != 0 && !allowFailure {
		let err = String(data: stderrData, encoding: .utf8) ?? ""
		let out = String(data: stdoutData, encoding: .utf8) ?? ""
		let detail = (err + out).trimmingCharacters(in: .whitespacesAndNewlines)
		throw ToolError.failed("\(URL(fileURLWithPath: executable).lastPathComponent) \(arguments.joined(separator: " ")) 失败（\(status)）：\(detail.prefix(800))")
	}
	return ProcessResult(
		status: status,
		stdout: String(data: stdoutData, encoding: .utf8) ?? "",
		stderr: String(data: stderrData, encoding: .utf8) ?? ""
	)
}

func isRoot() -> Bool { geteuid() == 0 }

func fail(_ message: String) -> Never {
	FileHandle.standardError.write(Data(("错误：" + message + "\n").utf8))
	exit(1)
}

func logInfo(_ message: String) {
	print(message)
	fflush(stdout)
}

func logError(_ message: String) {
	FileHandle.standardError.write(Data((message + "\n").utf8))
}

func shellQuote(_ value: String) -> String {
	return "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

func flushDNS() {
	_ = try? runProcess("/usr/bin/dscacheutil", ["-flushcache"], allowFailure: true)
	_ = try? runProcess("/usr/bin/killall", ["-9", "mDNSResponder"], allowFailure: true)
	usleep(300_000)
}

func readText(_ path: String) throws -> String {
	if !FileManager.default.fileExists(atPath: path) { return "" }
	return try String(contentsOfFile: path, encoding: .utf8)
}

/// 直接改已有文件内容，保留原来的属主/权限和 inode。
func writeTextPreservingFile(_ path: String, _ text: String) throws {
	if !FileManager.default.fileExists(atPath: path) {
		try Data(text.utf8).write(to: URL(fileURLWithPath: path))
		return
	}
	let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
	try handle.truncate(atOffset: 0)
	try handle.write(contentsOf: Data(text.utf8))
	try handle.close()
}

func setMode(_ path: String, _ mode: Int) throws {
	try FileManager.default.setAttributes([.posixPermissions: NSNumber(value: mode)], ofItemAtPath: path)
}

func ensureDirectory(_ path: String, mode: Int = 0o755) throws {
	try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true, attributes: [.posixPermissions: NSNumber(value: mode)])
	try setMode(path, mode)
}
