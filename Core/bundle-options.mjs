import { readFileSync } from "node:fs";

// One version source for the whole project: the VERSION file at the repo root.
// An explicit SIRIAIULTRA_VERSION override is also accepted for ad-hoc builds.
function findProjectVersion() {
	const given = (process.env.SIRIAIULTRA_VERSION || "").trim();
	if (given) return given;
	let dir = new URL(".", import.meta.url);
	for (let i = 0; i < 5; i++) {
		try {
			const value = readFileSync(new URL("VERSION", dir), "utf8").trim();
			if (value) return value;
		} catch {}
		dir = new URL("../", dir);
	}
	return JSON.parse(readFileSync(new URL("./package.json", import.meta.url), "utf8")).version;
}
export const projectVersion = findProjectVersion();

/**
 * esbuild 打包选项。build.mjs 和测试共用，保证测试跑的就是最终发布的那份代码。
 * 输出到 dist/，每个入口一个文件：SiriAIUltra.request.js、SiriAIUltra.account.js、SiriAIUltra.image.js、SiriAIUltra.panel.js、SiriAIUltra.web.js。
 */
export const bundleOptions = {
	entryPoints: {
		"SiriAIUltra.request": "src/request.entry.mjs",
		"SiriAIUltra.account": "src/account.entry.mjs",
		"SiriAIUltra.image": "src/image.entry.mjs",
		"SiriAIUltra.panel": "src/panel.entry.mjs",
		"SiriAIUltra.web": "src/web.entry.mjs",
	},
	outdir: "dist",
	bundle: true,
	// Surge 把脚本当普通脚本执行（不是 ES 模块），所以打成自执行函数
	format: "iife",
	// 取 util 的通用入口，不会带进 Node 专用的 node-fetch
	platform: "browser",
	target: "es2022",
	minify: true,
	legalComments: "none",
	// 固定严格模式，产物不随上级目录里的 tsconfig 变
	tsconfigRaw: { compilerOptions: { alwaysStrict: true } },
	// 设置面板的「关于」里显示版本号（src/web-api.mjs 里读它）
	define: { __SIRI_LLM_VERSION__: JSON.stringify(projectVersion) },
};
