import { spawnSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import tls from "node:tls";
import { CA_COMMON_NAME } from "./certs.mjs";
import { DAEMON_LABEL, SIRI_HOST } from "./constants.mjs";

export const SECURITY = "/usr/bin/security";
export const LAUNCHCTL = "/bin/launchctl";
export const SYSTEM_KEYCHAIN = "/Library/Keychains/System.keychain";

/**
 * @param {string} command
 * @param {string[]} args
 * @param {{allowFailure?:boolean,quiet?:boolean,timeout?:number}} [options]
 */
export function run(command, args, { allowFailure = false, quiet = false, timeout = 60_000 } = {}) {
	const result = spawnSync(command, args, { encoding: "utf8", stdio: ["ignore", "pipe", "pipe"], timeout });
	if (result.error && !allowFailure) throw result.error;
	if ((result.status ?? 1) !== 0 && !allowFailure) {
		const detail = `${result.stderr ?? ""}${result.stdout ?? ""}`.trim();
		throw new Error(`${path.basename(command)} ${args.join(" ")} 失败（${result.status ?? "无状态"}）：${detail.slice(0, 800)}`);
	}
	if (!quiet && (result.stderr ?? "").trim() && !allowFailure) process.stderr.write(result.stderr);
	return result;
}

export const isRoot = () => process.getuid?.() === 0;

/**
 * 把当前运行安装脚本的 Node 可执行文件复制进安装副本。
 *
 * Mac 不自带 Node；这台 Mac 上的 Node 是官网 pkg 安装的。安装时复制一份，
 * 之后 LaunchDaemon 和 siriaiultra 命令都不再依赖系统的 Node。
 * 在 APFS 上优先用 clonefile，空间和耗时都很小；不支持时自动退回普通复制。
 * @param {string} sourceNode
 * @param {string} dest
 */
export function bundleNodeRuntime(sourceNode, dest) {
	const source = fs.realpathSync(sourceNode);
	const target = path.resolve(dest);
	if (source === target) return target;
	fs.mkdirSync(path.dirname(target), { recursive: true, mode: 0o755 });
	const temp = `${target}.tmp-${process.pid}`;
	fs.rmSync(temp, { force: true });
	const cloneMode = fs.constants.COPYFILE_FICLONE ?? 0;
	try {
		fs.copyFileSync(source, temp, cloneMode);
	} catch {
		fs.copyFileSync(source, temp);
	}
	fs.chmodSync(temp, 0o755);
	fs.renameSync(temp, target);
	return target;
}

/** @param {number} ms */
export const wait = ms => new Promise(resolve => setTimeout(resolve, ms));

/** 读 hosts 文件；文件不存在时返回空串。 */
export const readHostsFile = file => {
	try {
		return fs.readFileSync(file, "utf8");
	} catch (error) {
		if (error.code === "ENOENT") return "";
		throw error;
	}
};

/**
 * 写回 hosts。直接覆盖原文件（不 rename），这样原文件的属主和权限不变。
 * @param {string} file
 * @param {string} text
 */
export function writeHostsFile(file, text) {
	fs.writeFileSync(file, text);
}

/**
 * 让 mDNSResponder 重新读 hosts。macOS 27.3 上实测只发 HUP 不够：hosts 已经
 * 恢复，dns.lookup 仍会返回上次的 127.0.0.1。这里直接结束 mDNSResponder，
 * launchd 会立刻拉起一个新的；这是让 hosts 改动立刻生效的可靠办法。
 * 失败不影响结果，只提示。
 */
export function flushDns(quiet = false) {
	for (const [command, args] of [
		["/usr/bin/dscacheutil", ["-flushcache"]],
		["/usr/bin/killall", ["-9", "mDNSResponder"]],
	]) {
		const result = run(command, args, { allowFailure: true });
		if (!quiet && result.status !== 0) process.stderr.write(`提示：${path.basename(command)} 刷新缓存失败，可忽略。\n`);
	}
}

/**
 * 在系统钥匙串里找当前所有叫 SiriAIUltra Local CA 的证书的 SHA-1。
 * @returns {string[]}
 */
export function findOurSystemCertificates(keychain = SYSTEM_KEYCHAIN) {
	const result = run(SECURITY, ["find-certificate", "-a", "-Z", "-c", CA_COMMON_NAME, keychain], { allowFailure: true });
	if (result.status !== 0) return [];
	return [...result.stdout.matchAll(/^SHA-1 hash: ([0-9A-Fa-f]+)\s*$/gm)].map(match => match[1].toLowerCase());
}

/** @param {string} caCertPath */
export function addTrust(caCertPath) {
	run(SECURITY, ["add-trusted-cert", "-d", "-r", "trustRoot", "-p", "ssl", "-k", SYSTEM_KEYCHAIN, caCertPath]);
}

/**
 * 用系统安全框架验证：系统是否真的信任我们为 host 签的证书。
 * @param {string} serverCertPath
 * @param {string} host
 */
export function verifySystemTrust(serverCertPath, host = SIRI_HOST) {
	const result = run(SECURITY, ["verify-cert", "-c", serverCertPath, "-p", "ssl", "-s", host, "-L", "-q", "-k", SYSTEM_KEYCHAIN], { allowFailure: true });
	return result.status === 0;
}

/**
 * 从系统钥匙串与 admin 信任设置里移除我们的 CA。
 * @param {{caSha1?:string,caCertPath?:string}} target
 */
export function removeTrust({ caSha1, caCertPath } = {}) {
	const fingerprints = new Set();
	if (caSha1) fingerprints.add(caSha1.toLowerCase());
	for (const value of findOurSystemCertificates()) fingerprints.add(value);
	if (caCertPath && fs.existsSync(caCertPath)) {
		// 先把 admin 级 trust settings 去掉，再删除钥匙串条目。顺序反了会留下
		// 指向已删证书的信任设置，后面重装同一 CA 时可能行为不一致。
		run(SECURITY, ["remove-trusted-cert", "-d", caCertPath], { allowFailure: true });
	}
	for (const value of fingerprints) {
		// -t 同时清掉用户级 trust settings。
		run(SECURITY, ["delete-certificate", "-t", "-Z", value, SYSTEM_KEYCHAIN], { allowFailure: true });
	}
}

/** @param {{launchdPlist:string}} layout */
export function isServiceLoaded(layout) {
	return run(LAUNCHCTL, ["print", `system/${DAEMON_LABEL}`], { allowFailure: true }).status === 0;
}

/** @param {{launchdPlist:string}} layout */
export function serviceState(layout) {
	const result = run(LAUNCHCTL, ["print", `system/${DAEMON_LABEL}`], { allowFailure: true });
	if (result.status !== 0) return "not-loaded";
	const state = /^\s*state\s*=\s*(.+)$/m.exec(result.stdout)?.[1]?.trim();
	const pid = /^\s*pid\s*=\s*(\d+)$/m.exec(result.stdout)?.[1];
	if (state === "running") return pid ? `running (pid ${pid})` : "running";
	return state || "loaded";
}
/** 停掉旧服务；没在运行也不报错。 */
export function bootoutService(layout) {
	run(LAUNCHCTL, ["bootout", `system/${DAEMON_LABEL}`], { allowFailure: true });
	// 旧系统/部署模式下的后备命令。
	run(LAUNCHCTL, ["remove", DAEMON_LABEL], { allowFailure: true });
}

/** @param {string} plistPath */
export function bootstrapService(plistPath) {
	// 先清掉可能存在的 disabled 状态，再加载。
	run(LAUNCHCTL, ["enable", `system/${DAEMON_LABEL}`], { allowFailure: true });
	run(LAUNCHCTL, ["bootstrap", "system", plistPath]);
}

/**
 * 等 launchd 里的服务把 127.0.0.1:443 的 TLS 服务拉起来。
 * 使用显式 ca，避免 Node 自己的根证书仓库与 macOS 系统信任不一致。
 * @param {{port?:number,caCert:string,timeoutMs?:number}} options
 */
export async function waitForTls({ port = 443, caCert, timeoutMs = 12_000 }) {
	const deadline = Date.now() + timeoutMs;
	let lastError;
	while (Date.now() < deadline) {
		const outcome = await new Promise(resolve => {
			const socket = tls.connect({ host: "127.0.0.1", port, servername: SIRI_HOST, ca: fs.readFileSync(caCert), rejectUnauthorized: true });
			const finish = (ok, error) => {
				socket.removeAllListeners();
				socket.destroy();
				resolve({ ok, error });
			};
			socket.setTimeout(1500, () => finish(false, new Error("TLS 连接超时")));
			socket.once("secureConnect", () => finish(true));
			socket.once("error", error => finish(false, error));
		});
		if (outcome.ok) return;
		lastError = outcome.error;
		await wait(300);
	}
	throw new Error(`服务没有在限定时间内就绪：${lastError?.message ?? "未知错误"}`);
}

/** @param {string} host @param {number} port */
export function portIsListening(host, port) {
	const result = run("/usr/sbin/lsof", ["-nP", `-iTCP:${port}`, "-sTCP:LISTEN"], { allowFailure: true });
	if (result.status !== 0) return false;
	return result.stdout.split(/\r?\n/).some(line => line.includes(`${host}:${port}`) || line.includes(`*:${port}`));
}

/**
 * 把运行所需文件复制到系统目录。只复制白名单里的项目，不复制 .git、测试、
 * node_modules 等等。
 * @param {string} sourceRoot
 * @param {string} appDir
 */
export function copyRuntime(sourceRoot, appDir) {
	const source = fs.realpathSync(sourceRoot);
	const target = path.resolve(appDir);
	if (source === target) return;
	const entries = ["bin", "src", "第三方源码", "package.json", "LICENSE"];
	for (const extra of ["README.md", "THIRD_PARTY_NOTICES.md"]) {
		if (fs.existsSync(path.join(source, extra))) entries.push(extra);
	}
	fs.rmSync(target, { recursive: true, force: true });
	fs.mkdirSync(target, { recursive: true, mode: 0o755 });
	for (const entry of entries) {
		const from = path.join(source, entry);
		if (!fs.existsSync(from)) continue;
		fs.cpSync(from, path.join(target, entry), {
			recursive: true,
			force: true,
			preserveTimestamps: true,
			filter: file => !/[\\/](?:\.git|node_modules|\.DS_Store|test|\.tmp)(?:[\\/]|$)/.test(file.slice(source.length)),
		});
	}
	const cli = path.join(target, "bin", "siriaiultra.mjs");
	if (fs.existsSync(cli)) fs.chmodSync(cli, 0o755);
}
