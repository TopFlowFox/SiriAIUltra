import path from "node:path";
import { fileURLToPath } from "node:url";

const HERE = path.dirname(fileURLToPath(import.meta.url));

/** 源码目录（未安装时的项目根，或安装后的 app 目录）。 */
export const SOURCE_ROOT = path.resolve(HERE, "..");
/** 工作区里保存的第三方源码，供源码模式和安装副本共用同一布局。 */
export const SOURCE_VENDOR_DIR = path.join(SOURCE_ROOT, "第三方源码", "siri-llm");
export const SOURCE_BUNDLE_DIR = path.join(SOURCE_VENDOR_DIR, "dist");

/** 系统级运行目录。安装的运行时副本放在 app/，可变数据放 var/。 */
export const SYSTEM_ROOT = "/Library/Application Support/SiriAIUltra";

/**
 * 生成一套安装布局。测试可以传入临时 root/hosts/launchd 目录，避免碰真实系统。
 * @param {string} [root] 系统根目录
 * @param {{hostsFile?:string,launchdDir?:string,cliLink?:string}} [options]
 */
export function makeLayout(root = SYSTEM_ROOT, { hostsFile = "/etc/hosts", launchdDir = "/Library/LaunchDaemons", cliLink = "/usr/local/bin/siriaiultra" } = {}) {
	return {
		root,
		appDir: path.join(root, "app"),
		runtimeDir: path.join(root, "app", "runtime"),
		nodeBinary: path.join(root, "app", "runtime", "node"),
		varDir: path.join(root, "var"),
		storeDir: path.join(root, "var", "store"),
		certDir: path.join(root, "var", "certs"),
		logDir: path.join(root, "var", "logs"),
		manifestPath: path.join(root, "install.json"),
		originalHostsPath: path.join(root, "var", "hosts.original"),
		hostsFile,
		launchdDir,
		launchdPlist: path.join(launchdDir, "com.neartop.siriaiultra.plist"),
		cliLink,
		daemonLog: path.join(root, "var", "logs", "daemon.log"),
		daemonErrLog: path.join(root, "var", "logs", "daemon.err.log"),
	};
}

/** 生产环境默认布局。 */
export const DEFAULT_LAYOUT = makeLayout();
