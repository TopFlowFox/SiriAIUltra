import Foundation

struct CertInfo {
	let caCert: String
	let caKey: String
	let serverCert: String
	let serverKey: String
	let identityP12: String
	let caSha1: String
	let serverSha1: String
	let created: Bool
}

private let opensslPath = "/usr/bin/openssl"
private let identityPassphrase = "siriaiultra-local"

private func certPaths(_ layout: Layout) -> (caCert: String, caKey: String, serverCert: String, serverKey: String, p12: String) {
	return (
		layout.certDir + "/ca.pem",
		layout.certDir + "/ca.key",
		layout.certDir + "/server.pem",
		layout.certDir + "/server.key",
		layout.certDir + "/identity.p12"
	)
}

private func openssl(_ args: [String], check: Bool = true) throws -> ProcessResult {
	return try runProcess(opensslPath, args, allowFailure: !check)
}

func sha1Fingerprint(certPath: String) throws -> String {
	let out = try openssl(["x509", "-in", certPath, "-noout", "-fingerprint", "-sha1"]).stdout
	guard let range = out.range(of: "(?i)(?:SHA1|sha1)\\s*Fingerprint=([0-9A-Fa-f:]+)", options: .regularExpression) else {
		throw ToolError.message("读不出证书的 SHA-1 指纹")
	}
	let line = String(out[range])
	guard let value = line.split(separator: "=").last else { throw ToolError.message("读不出证书的 SHA-1 指纹") }
	return value.replacingOccurrences(of: ":", with: "").lowercased()
}

private func serverCertificateText(_ paths: (caCert: String, caKey: String, serverCert: String, serverKey: String, p12: String)) throws -> String {
	return try openssl(["x509", "-in", paths.serverCert, "-noout", "-text"]).stdout
}

/// 检查已有证书是否完整、未过期、SAN 覆盖三个主机、证书和私钥匹配。
func inspectCertificates(_ layout: Layout) -> CertInfo? {
	let paths = certPaths(layout)
	let fm = FileManager.default
	guard fm.fileExists(atPath: paths.caCert), fm.fileExists(atPath: paths.caKey),
		  fm.fileExists(atPath: paths.serverCert), fm.fileExists(atPath: paths.serverKey) else {
		return nil
	}
	do {
		guard try openssl(["verify", "-CAfile", paths.caCert, paths.serverCert], check: false).status == 0 else { return nil }
		guard try openssl(["x509", "-in", paths.caCert, "-noout", "-checkend", "604800"], check: false).status == 0 else { return nil }
		guard try openssl(["x509", "-in", paths.serverCert, "-noout", "-checkend", "604800"], check: false).status == 0 else { return nil }
		let certPub = try openssl(["x509", "-in", paths.serverCert, "-noout", "-pubkey"]).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
		let keyPub = try openssl(["pkey", "-in", paths.serverKey, "-pubout"]).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !certPub.isEmpty, certPub == keyPub else { return nil }
		let text = try serverCertificateText(paths)
		for host in Const.managedHosts where !text.contains("DNS:\(host)") { return nil }
		return CertInfo(
			caCert: paths.caCert, caKey: paths.caKey, serverCert: paths.serverCert, serverKey: paths.serverKey,
			identityP12: paths.p12,
			caSha1: try sha1Fingerprint(certPath: paths.caCert),
			serverSha1: try sha1Fingerprint(certPath: paths.serverCert),
			created: false
		)
	} catch {
		return nil
	}
}

private func leafConfig() -> String {
	return """
	[req]
	distinguished_name=dn
	prompt=no
	req_extensions=v3
	[dn]
	CN=prod-yabuli.qianwen.com
	O=SiriAIUltra
	[v3]
	basicConstraints=critical,CA:FALSE
	keyUsage=critical,digitalSignature,keyEncipherment
	extendedKeyUsage=serverAuth
	subjectAltName=@alt
	[alt]
	\(Const.managedHosts.enumerated().map { "DNS.\($0.offset + 1)=\($0.element)" }.joined(separator: "\n"))
	"""
}

/// 生成或复用本地 CA / 服务器证书，并导出 NWListener 需要的 PKCS#12 identity。
func ensureCertificates(_ layout: Layout) throws -> CertInfo {
	try ensureDirectory(layout.certDir, mode: 0o700)
	if let existing = inspectCertificates(layout) {
		try? setMode(existing.caKey, 0o600)
		try? setMode(existing.serverKey, 0o600)
		try exportIdentityP12(layout)
		return existing
	}
	let paths = certPaths(layout)
	for name in ["ca.pem", "ca.key", "server.pem", "server.key", "server.csr", "leaf.cnf", "ca.srl", "identity.p12"] {
		try? FileManager.default.removeItem(atPath: layout.certDir + "/" + name)
	}
	_ = try openssl(["genrsa", "-out", paths.caKey, "2048"])
	_ = try openssl([
		"req", "-x509", "-new", "-nodes", "-key", paths.caKey,
		"-sha256", "-days", "1825", "-subj", "/CN=\(Const.caCommonName)/O=SiriAIUltra",
		"-out", paths.caCert,
		"-addext", "basicConstraints=critical,CA:TRUE",
		"-addext", "keyUsage=critical,keyCertSign,cRLSign",
	])
	_ = try openssl(["genrsa", "-out", paths.serverKey, "2048"])
	let configPath = layout.certDir + "/leaf.cnf"
	try leafConfig().write(toFile: configPath, atomically: false, encoding: .utf8)
	let csr = layout.certDir + "/server.csr"
	_ = try openssl(["req", "-new", "-key", paths.serverKey, "-out", csr, "-config", configPath])
	_ = try openssl([
		"x509", "-req", "-in", csr,
		"-CA", paths.caCert, "-CAkey", paths.caKey, "-CAcreateserial",
		"-out", paths.serverCert, "-days", "825", "-sha256",
		"-extfile", configPath, "-extensions", "v3",
	])
	try setMode(paths.caKey, 0o600)
	try setMode(paths.serverKey, 0o600)
	try setMode(paths.caCert, 0o644)
	try setMode(paths.serverCert, 0o644)
	_ = try openssl(["verify", "-CAfile", paths.caCert, paths.serverCert])
	try? FileManager.default.removeItem(atPath: csr)
	try? FileManager.default.removeItem(atPath: configPath)
	try exportIdentityP12(layout)
	guard let info = inspectCertificates(layout) else { throw ToolError.message("新生成的证书不可用") }
	return CertInfo(
		caCert: info.caCert, caKey: info.caKey, serverCert: info.serverCert, serverKey: info.serverKey,
		identityP12: info.identityP12, caSha1: info.caSha1, serverSha1: info.serverSha1, created: true
	)
}

func exportIdentityP12(_ layout: Layout) throws {
	let paths = certPaths(layout)
	_ = try openssl([
		"pkcs12", "-export", "-out", paths.p12,
		"-inkey", paths.serverKey, "-in", paths.serverCert, "-certfile", paths.caCert,
		"-passout", "pass:\(identityPassphrase)", "-name", "SiriAIUltraServer",
	])
	try setMode(paths.p12, 0o600)
}

let identityPass = identityPassphrase
