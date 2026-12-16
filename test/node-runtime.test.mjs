import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { test } from "node:test";
import { renderCliLauncher } from "../src/lifecycle.mjs";
import { bundleNodeRuntime } from "../src/macos.mjs";
import { makeLayout } from "../src/paths.mjs";

test("CLI 启动器：直接用安装副本自带的 Node，不依赖 PATH 里的 node", () => {
	const layout = makeLayout("/Library/Application Support/SiriAIUltra");
	const text = renderCliLauncher(layout);
	assert.match(text, /^#!\/bin\/sh\n/);
	assert.ok(text.includes("SiriAIUltra CLI launcher"));
	assert.ok(text.includes(layout.nodeBinary));
	assert.ok(text.includes(path.join(layout.appDir, "bin", "siriaiultra.mjs")));
	assert.ok(!/\bnode\s+.*siriaiultra/.test(text.replace(layout.nodeBinary, "")), "不应依赖 PATH 中的 node");
});

test("bundleNodeRuntime：复制、可执行位和原内容保持", () => {
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), "siriaiultra-node-runtime-"));
	try {
		const source = path.join(dir, "node-source");
		fs.writeFileSync(source, "#!/bin/sh\nprintf 'mock-node\\n'\n", { mode: 0o700 });
		const dest = path.join(dir, "runtime", "node");
		assert.equal(bundleNodeRuntime(source, dest), dest);
		assert.equal(fs.readFileSync(dest, "utf8"), fs.readFileSync(source, "utf8"));
		assert.equal(fs.statSync(dest).mode & 0o111, 0o111);
		// 同一个文件再次调用不应该清空或破坏它。
		bundleNodeRuntime(dest, dest);
		assert.ok(fs.existsSync(dest));
	} finally {
		fs.rmSync(dir, { recursive: true, force: true });
	}
});
