import assert from "node:assert/strict";
import { test } from "node:test";
import { surge } from "./surge-global.mjs";
import { ApiError, handleApi } from "../src/web-api.mjs";
import { openPanel } from "./panel-harness.mjs";

const RELAY = { Provider: "relay", RelayURL: "http://127.0.0.1:1/v1", RelayModel: "m1", RelayKey: "k", AccountText: "{model}" };
const SNAP = { ok: true, bridge: "siriaiultra", protocol: 1, version: "1.0", backend: "harness", sessionId: "session-d73f-test", hasSession: true, busy: false, queued: 0, lastAskedAt: null, lastError: null, online: true, available: true };
const seed = snapshot => ({ seed: () => surge.store.set("SiriAIUltraHarnessStatus", JSON.stringify(snapshot)) });

test("Harness 已连接：概览顶部换成 Harness 信息，密钥行显示 Harness设置，设置页账号名仍是模型名", async () => {
	const panel = await openPanel({ args: RELAY, ...seed(SNAP) });
	const hero = panel.hero();
	assert.equal(hero.querySelector(".eyebrow").textContent, "Harness");
	assert.equal(hero.querySelector(".big").textContent, "DeepSeek Harness");
	assert.equal(hero.querySelector(".badge").textContent, "已连接");
	assert.equal(panel.heroValue("密钥"), "Harness设置");
	assert.equal(panel.heroValue("设置页账号名"), "m1");
	assert.equal(panel.pill().text, "运行中");
	assert.equal(panel.hasHeroRow("最近测试"), false);
	panel.go("连接");
	assert.equal(panel.page(), "连接");
	assert.ok(panel.dump().includes("DeepSeek Harness 桥接"));
	assert.ok(panel.labels("DeepSeek Harness 桥接").includes("当前后端"));
	assert.ok(panel.dump().includes("桥接状态"));
});

test("连接页：可以从 Harness 切到 SiriAIUltra 自有模型，界面随新状态改变", async () => {
	let backend = "harness";
	const direct = async (action, init) => {
		if (action === "connection") {
			const body = JSON.parse(init.body);
			if (body.action === "backend") {
				backend = body.backend;
				return { status: 200, json: async () => ({ ...SNAP, backend }) };
			}
			return { status: 200, json: async () => ({ ...SNAP, backend }) };
		}
		try {
			const data = await handleApi(action, init.body);
			return { status: 200, json: async () => JSON.parse(JSON.stringify(data)) };
		} catch (error) {
			if (!(error instanceof ApiError)) throw error;
			return { status: error.status, json: async () => ({ ok: false, error: error.message }) };
		}
	};
	const panel = await openPanel({ args: RELAY, ...seed(SNAP), transport: direct });
	panel.go("连接");
	const button = panel.app.findAll(element => element.tagName === "BUTTON" && element.textContent === "SiriAIUltra 自有模型")[0];
	assert.ok(button);
	button.click();
	await panel.settle();
	assert.equal(backend, "direct");
	assert.deepEqual(panel.calls.at(-1), { action: "connection", url: "api/connection", body: { action: "backend", backend: "direct" }, headers: { "Content-Type": "application/json", "X-Siri-Token": "abc123" }, method: "POST", credentials: "omit" });
	panel.go("概览");
	const hero = panel.hero();
	assert.equal(hero.querySelector(".eyebrow").textContent, "中转");
	assert.equal(hero.querySelector(".big").textContent, "m1");
	assert.notEqual(panel.heroValue("密钥"), "Harness设置");
});

test("连接页：桥接离线时显示未连接，并可以点刷新", async () => {
	const panel = await openPanel({ args: RELAY, ...seed({ ...SNAP, online: false }) });
	panel.go("连接");
	assert.ok(panel.dump().includes("未连接"));
	assert.ok(panel.dump().includes("请确认 DeepSeek Harness 正在运行"));
	assert.ok(panel.app.findAll(element => element.tagName === "BUTTON").some(element => element.textContent === "刷新状态"));
});

test("连接页：四个 iOS 代理工具插件都有下载链接", async () => {
	const panel = await openPanel({ args: RELAY, ...seed(SNAP) });
	panel.go("连接");
	const links = panel.app.findAll(element => element.tagName === "A" && element.getAttribute("download"));
	assert.deepEqual(links.map(link => link.getAttribute("download")), ["Siri.LLM.sgmodule", "Siri.LLM.lpx", "Siri.LLM.quanx.conf", "Siri.LLM.stoverride"]);
	for (const link of links) {
		assert.equal(link.textContent, "下载");
		assert.ok(link.getAttribute("href").startsWith("https://raw.githubusercontent.com/TopFlowFox/SiriAIUltra/main/%E7%AC%AC%E4%B8%89%E6%96%B9%E6%BA%90%E7%A0%81/siri-llm/"));
	}
	assert.ok(panel.dump().includes("iOS 代理工具插件"));
});
