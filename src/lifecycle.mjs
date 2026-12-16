import fs from "node:fs";
import path from "node:path";
import { ensureCertificates, x509Sha1Fingerprint } from "./certs.mjs";
import { MANAGED_HOSTNAMES, PRODUCT_NAME } from "./constants.mjs";
import { applyManagedBlock, findHostsConflicts, hasManagedBlock, removeManagedBlock } from "./hosts.mjs";
import { writeLaunchDaemonPlist } from "./launchd.mjs";
import {
	addTrust,
	bootoutService,
	bootstrapService,
	bundleNodeRuntime,
	copyRuntime,
	findOurSystemCertificates,
	flushDns,
	isRoot,
	portIsListening,
	readHostsFile,
	removeTrust,
	verifySystemTrust,
	wait,
	waitForTls,
	writeHostsFile,
} from "./macos.mjs";
import { KeyValueStore } from "./store.mjs";

/**
 * @param {ReturnType<import('./paths.mjs').makeLayout>} layout
 */
export function readManifest(layout) {
	try {
		const value = JSON.parse(fs.readFileSync(layout.manifestPath, "utf8"));
		return value && typeof value === "object" ? value : null;
	} catch {
		return null;
	}
}

/** @param {ReturnType<import('./paths.mjs').makeLayout>} layout @param {object} value */
function writeManifest(layout, value) {
	const temp = `${layout.manifestPath}.tmp`;
	fs.writeFileSync(temp, `${JSON.stringify(value, null, 2)}\n`, { mode: 0o644 });
	fs.renameSync(temp, layout.manifestPath);
	fs.chmodSync(layout.manifestPath, 0o644);
}

/**
 * 把用户通过 CLI 给的设置写进 siri-llm 的 SiriLLMSettings 键。
 * 设置面板（由同一份 dist web bundle 服务）会读同一份数据。
 * @param {ReturnType<import('./paths.mjs').makeLayout>} layout
 * @param {Record<string,string>} settings
 */
export function seedSettings(layout, settings) {
	const entries = Object.entries(settings).filter(([, value]) => value !== undefined && value !== null);
	if (entries.length === 0) return;
	const store = new KeyValueStore(layout.storeDir);
	const current = store.readJson("SiriLLMSettings", {});
	const next = { ...(current && typeof current === "object" && !Array.isArray(current) ? current : {}), ...Object.fromEntries(entries.map(([key, value]) => [key, String(value)])) };
	store.write(JSON.stringify(next), "SiriLLMSettings");
}

/**
 * 安装副本里的 Node 是自带的：CLI 命令用一个 shell 包装器启动它，这样
 * 系统里以后没有 Node 也能执行 `siriaiultra status` / `restore`。
 * @param {ReturnType<import('./paths.mjs').makeLayout>} layout
 */
const CLI_LAUNCHER_MARKER = "SiriAIUltra CLI launcher";

const shellQuote = value => `'${String(value).replaceAll("'", "'\\''")}'`;

/** @param {ReturnType<import('./paths.mjs').makeLayout>} layout */
export function renderCliLauncher(layout) {
	const cliPath = path.join(layout.appDir, "bin", "siriaiultra.mjs");
	return [
		"#!/bin/sh",
		`# ${CLI_LAUNCHER_MARKER}. Managed by SiriAIUltra install/restore.`,
		`exec ${shellQuote(layout.nodeBinary)} ${shellQuote(cliPath)} "$@"`,
		"",
	].join("\n");
}

/** @param {string} file */
function isOurCliLauncher(file) {
	try {
		return fs.readFileSync(file, "utf8").includes(CLI_LAUNCHER_MARKER);
	} catch {
		return false;
	}
}

/**
 * 写入 `/usr/local/bin/siriaiultra` 启动器。若已经有旧版软链接（指向 app
 * 副本），把它替换成新启动器；若那个位置属于别的程序，宁可报错也不覆盖。
 * @param {ReturnType<import('./paths.mjs').makeLayout>} layout
 */
function ensureCliLink(layout) {
	const target = path.join(layout.appDir, "bin", "siriaiultra.mjs");
	fs.mkdirSync(path.dirname(layout.cliLink), { recursive: true, mode: 0o755 });
	let stat;
	try {
		stat = fs.lstatSync(layout.cliLink);
	} catch (error) {
		if (error.code !== "ENOENT") throw error;
	}
	if (stat) {
		if (stat.isSymbolicLink()) {
			const current = path.resolve(path.dirname(layout.cliLink), fs.readlinkSync(layout.cliLink));
			if (current === path.resolve(target)) {
				// 旧版安装留下的软链接。下面用 rename 把链接本身换成启动器。
			} else {
				throw new Error(`${layout.cliLink} 已指向其他位置：${fs.readlinkSync(layout.cliLink)}`);
			}
		} else if (stat.isFile() && isOurCliLauncher(layout.cliLink)) {
			// 重复安装：替换成最新路径。
		} else {
			throw new Error(`${layout.cliLink} 已存在，且不是 SiriAIUltra 创建的命令`);
		}
	}
	const temp = `${layout.cliLink}.tmp-${process.pid}`;
	fs.writeFileSync(temp, renderCliLauncher(layout), { mode: 0o755 });
	fs.chmodSync(temp, 0o755);
	fs.renameSync(temp, layout.cliLink);
}

/** @param {ReturnType<import('./paths.mjs').makeLayout>} layout */
export function removeCliLink(layout) {
	try {
		const stat = fs.lstatSync(layout.cliLink);
		if (stat.isSymbolicLink()) {
			const current = path.resolve(path.dirname(layout.cliLink), fs.readlinkSync(layout.cliLink));
			const target = path.join(layout.appDir, "bin", "siriaiultra.mjs");
			if (current === path.resolve(target)) {
				fs.unlinkSync(layout.cliLink);
				return true;
			}
		} else if (stat.isFile() && isOurCliLauncher(layout.cliLink)) {
			fs.unlinkSync(layout.cliLink);
			return true;
		}
	} catch (error) {
		if (error.code === "ENOENT") return false;
		throw error;
	}
	return false;
}

/** 看有没有已经占着 443 的别的进程，避免 launchd KeepAlive 进入重启循环。 */
async function waitUntilPortFree(port, timeoutMs = 6000) {
	const deadline = Date.now() + timeoutMs;
	while (Date.now() < deadline) {
		if (!portIsListening("127.0.0.1", port)) return true;
		await wait(250);
	}
	return !portIsListening("127.0.0.1", port);
}

/**
 * 安装并启动。调用前必须已 root（CLI 会自动用 sudo 重新执行）。
 * @param {{
 *  layout:ReturnType<import('./paths.mjs').makeLayout>,
 *  sourceRoot:string,
 *  sourceBundleDir:string,
 *  settings?:Record<string,string>,
 *  logger?:Console
 * }} options
 */
export async function install({ layout, sourceRoot, sourceBundleDir, settings = {}, logger = console }) {
	if (!isRoot()) throw new Error("安装需要管理员权限，请通过 sudo 或 CLI 的管理员提权重新执行");

	const previous = readManifest(layout);
	const hostsBefore = readHostsFile(layout.hostsFile);
	const conflicts = findHostsConflicts(hostsBefore);
	if (conflicts.length > 0) {
		throw new Error(`/etc/hosts 里已有指向别处的千问主机映射，先确认并移除后再安装：\n${conflicts.join("\n")}`);
	}

	try {
		fs.mkdirSync(layout.root, { recursive: true, mode: 0o755 });
		fs.mkdirSync(layout.varDir, { recursive: true, mode: 0o700 });
		fs.mkdirSync(layout.storeDir, { recursive: true, mode: 0o700 });
		fs.mkdirSync(layout.certDir, { recursive: true, mode: 0o700 });
		fs.mkdirSync(layout.logDir, { recursive: true, mode: 0o755 });

		// 先把旧服务停掉，否则替换 app 目录时旧进程虽然还在内存里跑，但日志和
		// 新进程会手忙脚乱。bootout 不存在的任务不会报错。
		bootoutService(layout);
		if (!(await waitUntilPortFree(443))) throw new Error("443 端口被其他程序占用，请先退出占用端口的程序再安装");

		// 读一下版本号，写进安装清单。
		let version = "";
		try {
			version = JSON.parse(fs.readFileSync(path.join(sourceRoot, "package.json"), "utf8")).version ?? "";
		} catch {
			// 版本号只用来展示。
		}

		// 首次安装时备份一份原始 hosts，用于“精确还原”。重复安装不要覆盖它。
		if (!fs.existsSync(layout.originalHostsPath)) {
			const original = hasManagedBlock(hostsBefore) ? removeManagedBlock(hostsBefore) : hostsBefore;
			fs.writeFileSync(layout.originalHostsPath, original, { mode: 0o600 });
		}

		// 安装运行时副本。之后 daemon 和 /usr/local/bin/siriaiultra 都只依赖它。
		copyRuntime(sourceRoot, layout.appDir);
		bundleNodeRuntime(process.execPath, layout.nodeBinary);
		if (!fs.existsSync(path.join(sourceBundleDir, "SiriLLM.request.js"))) throw new Error(`找不到第三方构建产物：${sourceBundleDir}`);
		const installedBundle = path.join(layout.appDir, "第三方源码", "siri-llm", "dist", "SiriLLM.request.js");
		if (!fs.existsSync(installedBundle)) throw new Error("运行时副本缺少 siri-llm 的构建产物");

		// 重装时先把上一套 CA 的 admin/user 信任和钥匙串条目清掉，后面再
		// 统一信任本轮 ensureCertificates 返回的 CA。这样无论证书是复用还是
		// 重新生成，都不会留下指向旧证书的信任设置。
		const oldCaPath = path.join(layout.certDir, "ca.pem");
		if (fs.existsSync(oldCaPath) || findOurSystemCertificates().length > 0) {
			removeTrust({ caSha1: previous?.caSha1, caCertPath: fs.existsSync(oldCaPath) ? oldCaPath : undefined });
		}
		const certs = ensureCertificates(layout.certDir);
		try {
			addTrust(certs.caCert);
		} catch (error) {
			if (!verifySystemTrust(certs.serverCert, "prod-yabuli.qianwen.com")) throw error;
		}
		if (!verifySystemTrust(certs.serverCert, "prod-yabuli.qianwen.com")) {
			throw new Error("已经把本地 CA 加入系统钥匙串，但系统仍不信任它；请在钥匙串访问里确认信任设置后重试");
		}

		writeHostsFile(layout.hostsFile, applyManagedBlock(hostsBefore, MANAGED_HOSTNAMES));
		flushDns();
		seedSettings(layout, settings);

		writeLaunchDaemonPlist(layout, { version });
		bootstrapService(layout.launchdPlist);

		try {
			await waitForTls({ port: 443, caCert: certs.caCert, timeoutMs: 15_000 });
		} catch (error) {
			throw new Error(`服务启动失败：${error.message}。请查看 ${layout.daemonErrLog} 或运行 siriaiultra logs`);
		}

		ensureCliLink(layout);
		writeManifest(layout, {
			product: PRODUCT_NAME,
			version,
			installedAt: new Date().toISOString(),
			installedBy: process.env.SUDO_USER || process.env.USER || "",
			sourceRoot: fs.realpathSync(sourceRoot),
			appDir: layout.appDir,
			systemRoot: layout.root,
			hostsFile: layout.hostsFile,
			hosts: MANAGED_HOSTNAMES,
			caSha1: certs.caSha1,
			serverSha1: certs.serverSha1,
			caCommonName: "SiriAIUltra Local CA",
			nodePath: layout.nodeBinary,
			launchdPlist: layout.launchdPlist,
			cliLink: layout.cliLink,
			daemonLog: layout.daemonLog,
		});

		logger.info?.("[install] 安装完成");
		return { version, certs, layout, appVersion: version };
	} catch (error) {
		if (/no user interaction possible/i.test(String(error?.message ?? ""))) {
			error.message += "\n提示：系统拒绝了无图形交互进程改证书信任。请在这个 Mac 已登录桌面的「终端」里运行安装，并按系统的密码/授权对话框操作；不要通过无界面的远程会话安装。";
		}
		logger.error?.(`[install] 失败：${error.message}`);
		logger.error?.("[install] 正在回滚这次安装造成的系统改动…");
		try {
			await restore({ layout, logger });
		} catch (rollbackError) {
			logger.error?.(`[install] 回滚也失败了：${rollbackError.message}`);
		}
		throw error;
	}
}

/**
 * 一键还原：停止服务，恢复 hosts，移除本地 CA 的信任和证书，删除自启项、
 * 命令软链接以及安装目录。用户保存在 /etc/hosts 的其他内容和其他证书不动。
 * @param {{layout:ReturnType<import('./paths.mjs').makeLayout>, logger?:Console}} options
 */
export async function restore({ layout, logger = console }) {
	if (!isRoot()) throw new Error("还原需要管理员权限，请通过 sudo 或 CLI 的管理员提权重新执行");
	const notes = [];
	const manifest = readManifest(layout);

	bootoutService(layout);
	await wait(400);
	if (fs.existsSync(layout.launchdPlist)) {
		fs.rmSync(layout.launchdPlist, { force: true });
		notes.push("已移除 launchd 自启项");
	}

	// 先恢复 hosts，让千问域名回到正常解析。
	try {
		const current = readHostsFile(layout.hostsFile);
		if (fs.existsSync(layout.originalHostsPath)) {
			const original = fs.readFileSync(layout.originalHostsPath, "utf8");
			const installed = applyManagedBlock(original, manifest?.hosts ?? MANAGED_HOSTNAMES);
			if (current === installed) {
				writeHostsFile(layout.hostsFile, original);
				notes.push("已恢复原始 hosts");
			} else if (hasManagedBlock(current)) {
				writeHostsFile(layout.hostsFile, removeManagedBlock(current));
				notes.push("已移除 hosts 中的 SiriAIUltra 托管块（保留了后来新增的其他内容）");
			}
		} else if (hasManagedBlock(current)) {
			writeHostsFile(layout.hostsFile, removeManagedBlock(current));
			notes.push("已移除 hosts 中的 SiriAIUltra 托管块");
		}
		flushDns();
		await wait(500);
	} catch (error) {
		notes.push(`hosts 恢复需要手动检查：${error.message}`);
	}

	const caCertPath = path.join(layout.certDir, "ca.pem");
	let caSha1 = manifest?.caSha1;
	if (!caSha1 && fs.existsSync(caCertPath)) {
		try {
			caSha1 = x509Sha1Fingerprint(caCertPath);
		} catch {
			// 证书已经损坏时，removeTrust 会按 CA Common Name 再找一遍。
		}
	}
	removeTrust({ caSha1, caCertPath: fs.existsSync(caCertPath) ? caCertPath : undefined });
	notes.push("已移除 SiriAIUltra 本地 CA 的信任和证书（如有）");

	if (removeCliLink(layout)) notes.push("已移除 /usr/local/bin/siriaiultra 命令");

	if (fs.existsSync(layout.root)) {
		fs.rmSync(layout.root, { recursive: true, force: true });
		notes.push("已删除应用副本、本地状态和日志");
	}

	flushDns();
	await wait(500);
	for (const note of notes) logger.info?.(`[restore] ${note}`);
	return notes;
}
