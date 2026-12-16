import assert from "node:assert/strict";
import { test } from "node:test";
import { openPanel } from "./panel-harness.mjs";

const RELAY = { Provider: "relay", RelayURL: "http://127.0.0.1:1/v1", RelayModel: "m1" };

test("界面语言：默认跟随系统，英文 / 日文 / 韩文都换掉导航与页面文字；不认识的语言回退英文", async () => {
	const cases = [
		{ navigator: { language: "en-US", languages: ["en-US"] }, tabs: ["Overview", "Model", "Prompts", "Takeover", "Chat history", "Connection", "Settings"] },
		{ navigator: { language: "ja-JP", languages: ["ja-JP"] }, tabs: ["概要", "モデル", "プロンプト", "引き継ぎ", "チャット履歴", "接続", "設定"] },
		{ navigator: { language: "ko-KR", languages: ["ko-KR"] }, tabs: ["개요", "모델", "프롬프트", "인계", "채팅 기록", "연결", "설정"] },
		{ navigator: { language: "fr-FR", languages: ["fr-FR"] }, tabs: ["Overview", "Model", "Prompts", "Takeover", "Chat history", "Connection", "Settings"] },
		{ navigator: { language: "fr-FR", languages: ["fr-FR", "ko-KR"] }, tabs: ["개요", "모델", "프롬프트", "인계", "채팅 기록", "연결", "설정"] },
	];
	for (const item of cases) {
		const panel = await openPanel({ args: RELAY, navigator: item.navigator });
		assert.deepEqual(panel.tabNames(), item.tabs, JSON.stringify(item.navigator));
	}
});

test("界面语言：设置页可选、写 localStorage、重开后保持；选「跟随系统」会回到当前系统语言", async () => {
	const stored = new Map();
	const storage = { getItem: key => stored.get(key) ?? null, setItem: (key, value) => stored.set(key, String(value)), removeItem: key => stored.delete(key) };
	const navigator = { language: "en-US", languages: ["en-US"] };
	const panel = await openPanel({ args: RELAY, navigator, localStorage: storage });
	panel.go("Settings");
	assert.ok(panel.labels("General").includes("Interface language"));
	const select = panel.select("General", "Interface language");
	assert.equal(select.value, "auto");
	panel.choose(select, "ja");
	assert.equal(panel.page(), "設定");
	assert.equal(stored.get("SiriAIUltraLang"), "ja");

	const reopened = await openPanel({ args: RELAY, navigator, localStorage: storage });
	assert.equal(reopened.page(), "概要");
	reopened.go("設定");
	reopened.choose(reopened.select("一般", "表示言語"), "auto");
	assert.equal(reopened.page(), "Settings");
	assert.equal(stored.get("SiriAIUltraLang"), "auto");
});
