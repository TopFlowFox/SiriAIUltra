import assert from "node:assert/strict";
import { test } from "node:test";
import { setInput, surge } from "./surge-global.mjs";
import { run } from "../src/main.mjs";
import { argString, reply, siriBody, startUpstream } from "./helpers.mjs";

const ask = async (args, text) => {
	surge.done.length = 0;
	setInput({
		body: siriBody([{ type: "text", text }]),
		argument: argString(args),
		headers: {},
		url: "https://prod-yabuli.qianwen.com/v1/sessions/responses",
	});
	await run();
	assert.equal(surge.done.length, 1);
	assert.equal(surge.done[0].response.status, 200);
	return surge.done[0].response.body;
};

test("Harness 模式：多轮 Siri 提问都记到固定的 Harness 会话 ID，而不是一条消息一个会话", async t => {
	surge.reset();
	let answer = 0;
	const up = await startUpstream((_, res) => reply(res, { choices: [{ message: { role: "assistant", content: `答${++answer}` } }] }));
	t.after(() => up.close());
	const args = {
		Provider: "relay",
		RelayURL: `${up.url}/v1`,
		RelayKey: "k",
		RelayModel: "siriaiultra-harness",
		HarnessSessionId: "session-d73f-test",
	};
	const first = await ask(args, "第一句");
	await ask(args, "第二句");
	const stored = JSON.parse(surge.store.get("SiriAIUltraSessions"));
	assert.deepEqual(Object.keys(stored), ["session-d73f-test"], "Harness 多轮应只有一个聊天记录条目");
	assert.equal(stored["session-d73f-test"].messages.length, 4, "两轮共四条消息");
	assert.deepEqual(stored["session-d73f-test"].messages.map(message => message.role), ["user", "assistant", "user", "assistant"]);
	assert.ok(first.includes('"id":"session-d73f-test"'), "返回给 Siri 的 session_id 也用 Harness 的会话 ID");
	assert.equal(up.requests.length, 2);
});

test("普通自有模型仍按 Siri 自己带来的会话号分开记，不套用 Harness 的固定会话", async t => {
	surge.reset();
	const up = await startUpstream((_, res) => reply(res, { choices: [{ message: { role: "assistant", content: "好" } }] }));
	t.after(() => up.close());
	const args = { Provider: "relay", RelayURL: `${up.url}/v1`, RelayKey: "k", RelayModel: "m" };
	await ask(args, "第一句");
	await ask(args, "第二句");
	const stored = JSON.parse(surge.store.get("SiriAIUltraSessions"));
	assert.equal(Object.keys(stored).length, 2, "没有 HarnessSessionId 时保持原样：每次新 Siri 会话一条");
});
