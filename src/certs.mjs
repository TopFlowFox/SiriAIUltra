import { execFileSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { MANAGED_HOSTNAMES } from "./constants.mjs";

export const OPENSSL = "/usr/bin/openssl";
export const CA_COMMON_NAME = "SiriAIUltra Local CA";
export const CERT_FILES = {
	caCert: "ca.pem",
	caKey: "ca.key",
	serverCert: "server.pem",
	serverKey: "server.key",
};

function openssl(args, options = {}) {
	try {
		return execFileSync(OPENSSL, args, { encoding: "utf8", stdio: ["ignore", "pipe", "pipe"], ...options });
	} catch (error) {
		const detail = (error.stderr || error.stdout || error.message || "").toString().trim();
		throw new Error(`openssl 失败：${detail.slice(0, 500)}`);
	}
}

function leafConfig(hostnames) {
	return [
		"[req]",
		"distinguished_name=dn",
		"prompt=no",
		"req_extensions=v3",
		"[dn]",
		"CN=prod-yabuli.qianwen.com",
		"O=SiriAIUltra",
		"[v3]",
		"basicConstraints=critical,CA:FALSE",
		"keyUsage=critical,digitalSignature,keyEncipherment",
		"extendedKeyUsage=serverAuth",
		"subjectAltName=@alt",
		"[alt]",
		...hostnames.map((host, index) => `DNS.${index + 1}=${host}`),
		"",
	].join("\n");
}

/** @param {string} text */
function sha1FromFingerprint(text) {
	const match = /(?:SHA1|sha1)\s*Fingerprint=([0-9A-Fa-f:]+)/.exec(text);
	if (!match) throw new Error("读不出证书的 SHA-1 指纹");
	return match[1].replaceAll(":", "").toLowerCase();
}

/** @param {string} dir */
export function certPaths(dir) {
	return {
		caCert: path.join(dir, CERT_FILES.caCert),
		caKey: path.join(dir, CERT_FILES.caKey),
		serverCert: path.join(dir, CERT_FILES.serverCert),
		serverKey: path.join(dir, CERT_FILES.serverKey),
	};
}

/** @param {string} certPath */
export function x509Sha1Fingerprint(certPath) {
	return sha1FromFingerprint(openssl(["x509", "-in", certPath, "-noout", "-fingerprint", "-sha1"]));
}

/**
 * 检查一套证书是否还能继续用。CA 或叶子证书 7 天内到期就当作不能用。
 * @param {string} dir
 * @returns {{usable:boolean,reason?:string,info?:object}}
 */
export function inspectCertificates(dir) {
	const files = certPaths(dir);
	for (const file of Object.values(files)) {
		if (!fs.existsSync(file)) return { usable: false, reason: "证书文件不全" };
	}
	try {
		openssl(["verify", "-CAfile", files.caCert, files.serverCert]);
		openssl(["x509", "-in", files.caCert, "-noout", "-checkend", "604800"]);
		openssl(["x509", "-in", files.serverCert, "-noout", "-checkend", "604800"]);
		const certPublic = openssl(["x509", "-in", files.serverCert, "-noout", "-pubkey"]).trim();
		const keyPublic = openssl(["pkey", "-in", files.serverKey, "-pubout"]).trim();
		if (!certPublic || certPublic !== keyPublic) return { usable: false, reason: "服务器证书和私钥不匹配" };
		const certificateText = openssl(["x509", "-in", files.serverCert, "-noout", "-text"]);
		for (const host of MANAGED_HOSTNAMES) {
			if (!certificateText.includes(`DNS:${host}`)) return { usable: false, reason: `证书不包含 ${host}` };
		}
		return {
			usable: true,
			info: { ...files, caSha1: x509Sha1Fingerprint(files.caCert), serverSha1: x509Sha1Fingerprint(files.serverCert) },
		};
	} catch (error) {
		return { usable: false, reason: error.message };
	}
}

/**
 * 生成或复用一套本地 CA / 服务器证书。
 * @param {string} dir 证书目录
 * @param {{force?:boolean,hostnames?:string[]}} [options]
 */
export function ensureCertificates(dir, { force = false, hostnames = MANAGED_HOSTNAMES } = {}) {
	fs.mkdirSync(dir, { recursive: true, mode: 0o700 });
	fs.chmodSync(dir, 0o700);
	if (!force) {
		const checked = inspectCertificates(dir);
		if (checked.usable) {
			fs.chmodSync(path.join(dir, CERT_FILES.caKey), 0o600);
			fs.chmodSync(path.join(dir, CERT_FILES.serverKey), 0o600);
			return { created: false, ...checked.info };
		}
	}

	const files = certPaths(dir);
	// 只清理本模块自己管理的五个文件，不碰目录里的其他东西。
	for (const name of [...Object.values(CERT_FILES), "server.csr", "leaf.cnf", "ca.srl"]) {
		fs.rmSync(path.join(dir, name), { force: true });
	}
	try {
		openssl(["genrsa", "-out", files.caKey, "2048"]);
		openssl([
			"req", "-x509", "-new", "-nodes", "-key", files.caKey,
			"-sha256", "-days", "1825", "-subj", `/CN=${CA_COMMON_NAME}/O=SiriAIUltra`,
			"-out", files.caCert,
			"-addext", "basicConstraints=critical,CA:TRUE",
			"-addext", "keyUsage=critical,keyCertSign,cRLSign",
		]);
		openssl(["genrsa", "-out", files.serverKey, "2048"]);
		const configPath = path.join(dir, "leaf.cnf");
		fs.writeFileSync(configPath, leafConfig(hostnames), { mode: 0o600 });
		openssl(["req", "-new", "-key", files.serverKey, "-out", path.join(dir, "server.csr"), "-config", configPath]);
		openssl([
			"x509", "-req", "-in", path.join(dir, "server.csr"),
			"-CA", files.caCert, "-CAkey", files.caKey, "-CAcreateserial",
			"-out", files.serverCert, "-days", "825", "-sha256",
			"-extfile", configPath, "-extensions", "v3",
		]);
		fs.chmodSync(files.caKey, 0o600);
		fs.chmodSync(files.serverKey, 0o600);
		fs.chmodSync(files.caCert, 0o644);
		fs.chmodSync(files.serverCert, 0o644);
		openssl(["verify", "-CAfile", files.caCert, files.serverCert]);
		const checked = inspectCertificates(dir);
		if (!checked.usable) throw new Error(checked.reason || "新生成的证书不可用");
		return { created: true, ...checked.info };
	} finally {
		// 只在临时工具文件生成后清理它们；证书本体和私钥保留。
		for (const name of ["server.csr", "leaf.cnf"]) fs.rmSync(path.join(dir, name), { force: true });
	}
}
