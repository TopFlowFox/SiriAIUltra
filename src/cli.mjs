import { spawnSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { DEFAULT_ARGUMENT, startBridge } from "./runtime.mjs";
import { DEFAULT_LAYOUT, SOURCE_BUNDLE_DIR, SOURCE_ROOT } from "./paths.mjs";
import { install, readManifest, restore } from "./lifecycle.mjs";
import { MANAGED_HOSTNAMES, PRODUCT_NAME } from "./constants.mjs";
import { hasManagedBlock } from "./hosts.mjs";
import { isRoot, readHostsFile, run, serviceState } from "./macos.mjs";
import { certPaths } from "./certs.mjs";

const VERSION = JSON.parse(fs.readFileSync(new URL("../package.json", import.meta.url), "utf8")).version;
const PANEL_URL = "https://oauth2-open.qianwen.com/gateway/oauth/banned";
const SELF = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..", "bin", "siriaiultra.mjs");
const BUILD_PROVIDER_ARGS = { grok: "Grok", claude: "Claude", openai: "OpenAI", gemini: "Gemini", deepseek: "DeepSeek" };

const HELP = `SiriAIUltra ${VERSION}
不依赖第三方代理客户端的 macOS Siri 本地模型网关。

用法：
  siriaiultra install [选项]
      安装本地 CA、hosts 映射、LaunchDaemon 和 /usr/local/bin/siriaiultra。
      -  --provider <grok|claude|openai|gemini|deepseek|relay>
      -  --api-key <key>      配合 --provider；relay 时写入 RelayKey
      -  --model <name>       配合 --provider；relay 时写入 RelayModel
      -  --base-url <url>     relay 的地址（写到 /v1）
      -  --api-format <openai|anthropic>  relay 的格式
      -  --set NAME=VALUE     直接写 siri-llm 的设置（可重复）
      不提供模型选项也可以：安装后在设置面板里配置。

  siriaiultra status
      查看安装、hosts、服务状态。

  siriaiultra restore
      一键还原：停止服务、恢复 hosts、移除信任证书、自启项、命令和本地数据。
      本命令和 install 会自动通过 sudo 重新执行，需要输入 macOS 管理员密码。

  siriaiultra logs [行数]
      查看最近日志（需要管理员权限）。

  siriaiultra open
      在浏览器打开设置面板入口。

  siriaiultra version | help

设置面板：
  ${PANEL_URL}
  安装后这个地址会被本机服务接管；也可以在设置面板里选择模型、填密钥、测试连接。

还原：
  siriaiultra restore

说明：
  - 默认监听 127.0.0.1:443，不开放给局域网；
  - hosts 只会改 ${MANAGED_HOSTNAMES.join("、")}；
  - 不安装任何第三方代理 App，也不建立 VPN/Network Extension。
`;

function parseOptions(argv) {
	const options = { _: [], set: [] };
	for (let index = 0; index < argv.length; index++) {
		const item = argv[index];
		if (item === "--") {
			options._.push(...argv.slice(index + 1));
			break;
		}
		if (!item.startsWith("--")) {
			options._.push(item);
			continue;
		}
		let name = item.slice(2);
		let value;
		const equals = name.indexOf("=");
		if (equals >= 0) {
			value = name.slice(equals + 1);
			name = name.slice(0, equals);
		} else if (index + 1 < argv.length && !argv[index + 1].startsWith("--")) {
			value = argv[++index];
		} else {
			value = true;
		}
		if (name === "set") options.set.push(value);
		else options[name] = value;
	}
	return options;
}

function assertNoUnknown(options, allowed, command) {
	const names = new Set(allowed);
	for (const key of Object.keys(options)) {
		if (key === "_" || key === "set" || key === "help") continue;
		if (!names.has(key)) throw new Error(`${command} 不认识选项 --${key}`);
	}
}

/** 需要 root 的命令在非 root 时通过 sudo 重新执行自己。 */
function ensureAdmin() {
	if (isRoot() || process.env.SIRIAIULTRA_AS_ROOT === "1") return;
	if (!process.stdin.isTTY) {
		throw new Error("这个操作需要管理员权限。请在终端里运行同样的命令，并按提示输入 Mac 登录密码。");
	}
	console.error("SiriAIUltra 需要管理员权限：接下来可能在终端要求输入 Mac 登录密码，并弹出系统证书信任授权框（都允许即可）。");
	const result = spawnSync("/usr/bin/sudo", [process.execPath, SELF, ...process.argv.slice(2)], { stdio: "inherit" });
	process.exit(result.status ?? 1);
}

function allowedSetting(name) {
	if (name === "CustomIds") return true;
	if (/^Custom_[a-z0-9]{3,12}_[A-Za-z]+$/.test(name)) return true;
	return Object.hasOwn(JSON.parse(DEFAULT_ARGUMENT), name);
}

/**
 * 把 CLI 的便捷参数转成 siri-llm 设置的 Name -> Value。
 * @param {ReturnType<typeof parseOptions>} options
 */
function settingsFromOptions(options) {
	const settings = {};
	const provider = typeof options.provider === "string" ? options.provider.toLowerCase() : "";
	if (provider) {
		settings.Provider = provider === "xai" ? "grok" : provider === "anthropic" ? "claude" : provider === "gpt" || provider === "chatgpt" ? "openai" : provider;
		const arg = BUILD_PROVIDER_ARGS[settings.Provider];
		if (arg) {
			if (options["api-key"] !== undefined) settings[`${arg}Key`] = String(options["api-key"]);
			if (options.model !== undefined) settings[`${arg}Model`] = String(options.model);
			if (options["base-url"] !== undefined) throw new Error("内置服务商的地址是固定的；自定义地址请使用 --provider relay 或设置面板");
		} else if (settings.Provider === "relay") {
			if (options["base-url"] !== undefined) settings.RelayURL = String(options["base-url"]);
			if (options["api-key"] !== undefined) settings.RelayKey = String(options["api-key"]);
			if (options.model !== undefined) settings.RelayModel = String(options.model);
			if (options["api-format"] !== undefined) settings.RelayFormat = String(options["api-format"]).toLowerCase();
		} else {
			throw new Error(`不认识的 provider：${options.provider}。可以用 grok、claude、openai、gemini、deepseek、relay，或安装后在设置面板里添加自定义服务商。`);
		}
	} else if (["api-key", "model", "base-url", "api-format"].some(name => options[name] !== undefined)) {
		throw new Error("--api-key、--model、--base-url、--api-format 需要和 --provider 一起使用");
	}

	for (const pair of options.set) {
		if (typeof pair !== "string" || !pair.includes("=")) throw new Error("--set 的格式是 --set NAME=VALUE");
		const index = pair.indexOf("=");
		const name = pair.slice(0, index);
		const value = pair.slice(index + 1);
		if (!allowedSetting(name)) throw new Error(`--set 不认识的设置项：${name}`);
		settings[name] = value;
	}
	return settings;
}

function printInstallSummary() {
	console.log(`\n${PRODUCT_NAME} 已安装并启动。`);
	console.log(`设置面板：${PANEL_URL}`);
	console.log("如果还没有配置模型，请在上面的面板里选择服务商、填密钥、点测试并保存；");
	console.log("也可以运行 `siriaiultra install --provider deepseek --api-key \"$KEY\" --model deepseek-flash` 重新安装并写入配置。");
	console.log("一键还原：siriaiultra restore");
	console.log("日志：sudo siriaiultra logs");
}

async function commandInstall(argv) {
	const options = parseOptions(argv);
	if (options.help) {
		console.log(HELP);
		return;
	}
	assertNoUnknown(options, ["provider", "api-key", "model", "base-url", "api-format", "help"], "install");
	if (options._.length > 0) throw new Error(`install 不需要位置参数：${options._.join(" ")}`);
	const settings = settingsFromOptions(options);
	ensureAdmin();
	await install({ layout: DEFAULT_LAYOUT, sourceRoot: SOURCE_ROOT, sourceBundleDir: SOURCE_BUNDLE_DIR, settings });
	printInstallSummary();
}

async function commandRestore(argv) {
	const options = parseOptions(argv);
	if (options.help) {
		console.log("用法：siriaiultra restore\n停止服务并恢复安装前的 hosts、证书信任、自启项和命令。");
		return;
	}
	assertNoUnknown(options, ["help"], "restore");
	ensureAdmin();
	await restore({ layout: DEFAULT_LAYOUT });
	console.log("还原完成。");
}

function commandStatus(argv) {
	if (argv.includes("--help")) {
		console.log("用法：siriaiultra status\n查看安装、hosts 和 launchd 服务状态。");
		return;
	}
	const manifest = readManifest(DEFAULT_LAYOUT);
	const hosts = readHostsFile(DEFAULT_LAYOUT.hostsFile);
	const state = serviceState(DEFAULT_LAYOUT);
	console.log(`${PRODUCT_NAME} ${VERSION}`);
	console.log(`安装状态：${manifest ? "已安装" : "未安装"}`);
	if (manifest) {
		console.log(`安装版本：${manifest.version || "未知"}`);
		console.log(`安装时间：${manifest.installedAt || "未知"}`);
		console.log(`运行副本：${manifest.appDir || DEFAULT_LAYOUT.appDir}`);
	}
	console.log(`服务状态：${state}`);
	console.log(`hosts 接管：${hasManagedBlock(hosts) ? "已写入" : "未写入"}`);
	console.log(`设置面板：${PANEL_URL}`);
	if (manifest) {
		console.log(`日志：${manifest.daemonLog || DEFAULT_LAYOUT.daemonLog}`);
		console.log("还原：siriaiultra restore");
	}
}

function commandLogs(argv) {
	if (argv.includes("--help")) {
		console.log("用法：siriaiultra logs [行数]\n查看最近日志；需要管理员权限。");
		return;
	}
	const args = argv.filter(item => !item.startsWith("-"));
	const lines = Math.max(1, Math.min(2000, Number.parseInt(args[0] ?? "80", 10) || 80));
	const manifest = readManifest(DEFAULT_LAYOUT);
	const file = manifest?.daemonLog || DEFAULT_LAYOUT.daemonLog;
	let text;
	try {
		text = fs.readFileSync(file, "utf8");
	} catch (error) {
		if (error.code === "ENOENT") {
			console.log("还没有日志文件（服务可能没有启动过）。");
			return;
		}
		if (error.code === "EACCES") throw new Error("读取日志需要管理员权限，请用：sudo siriaiultra logs");
		throw error;
	}
	console.log(text.split(/\r?\n/).slice(-lines).join("\n"));
}

function commandOpen(argv) {
	if (argv.includes("--help")) {
		console.log(`用法：siriaiultra open\n在默认浏览器打开设置面板入口。\n入口：${PANEL_URL}`);
		return;
	}
	run("/usr/bin/open", [PANEL_URL]);
}

async function commandDaemon(argv) {
	const options = parseOptions(argv);
	if (options.help) {
		console.log("内部命令：由 launchd 以 root 启动本地 HTTPS 接管服务；也可以手动以 root 前台运行。");
		return;
	}
	if (!isRoot()) throw new Error("daemon 必须以 root 运行（正常使用时由 launchd 启动）");
	const port = options.port === undefined ? 443 : Number(options.port);
	if (!Number.isInteger(port) || port < 1 || port > 65535) throw new Error("--port 必须是 1 到 65535 的整数");
	const certs = certPaths(DEFAULT_LAYOUT.certDir);
	for (const file of [certs.serverCert, certs.serverKey]) if (!fs.existsSync(file)) throw new Error(`找不到证书 ${file}，请先运行 siriaiultra install`);
	const bridge = await startBridge({
		port,
		cert: certs.serverCert,
		key: certs.serverKey,
		storeDir: DEFAULT_LAYOUT.storeDir,
		bundleDir: SOURCE_BUNDLE_DIR,
	});
	console.log(`[daemon] SiriAIUltra ${VERSION} 已启动，pid=${process.pid}`);
	let stopping = false;
	const shutdown = async signal => {
		if (stopping) return;
		stopping = true;
		console.log(`[daemon] 收到 ${signal}，正在停止`);
		const closing = bridge.close();
		const force = setTimeout(() => {
			bridge.server.closeAllConnections?.();
		}, 800);
		force.unref?.();
		try {
			await closing;
		} finally {
			clearTimeout(force);
			process.exit(0);
		}
	};
	process.on("SIGTERM", () => void shutdown("SIGTERM"));
	process.on("SIGINT", () => void shutdown("SIGINT"));
}

export async function main(argv = process.argv.slice(2)) {
	const args = [...argv];
	const command = args[0] && !args[0].startsWith("-") ? args.shift() : "help";
	switch (command) {
		case "install":
			await commandInstall(args);
			break;
		case "restore":
			await commandRestore(args);
			break;
		case "status":
			commandStatus(args);
			break;
		case "logs":
			commandLogs(args);
			break;
		case "open":
			commandOpen(args);
			break;
		case "daemon":
			await commandDaemon(args);
			break;
		case "version":
			console.log(VERSION);
			break;
		case "help":
		case "--help":
		case "-h":
			console.log(HELP);
			break;
		default:
			throw new Error(`不认识的命令：${command}\n运行 siriaiultra help 查看用法`);
	}
}
