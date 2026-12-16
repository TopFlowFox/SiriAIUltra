import assert from "node:assert/strict";
import { test } from "node:test";
import {
	decodeSiriSse,
	jsonReply,
	openaiReply,
	relaySettings,
	siriBody,
	startMockModel,
	startTestBridge,
} from "./helpers.mjs";

const SIRI_UA = "Siri (iPhone - Version 27.3.0)";
const OPENAI = "oauth2-open.qianwen.com";
const IMAGE_HOST = "yabuli-sh-prod.oss-cn-shanghai.aliyuncs.com";

/** 从响应体里找第一个会话号 */
function sessionIdOf(sse) {
	const frame = decodeSiriSse(sse).frames.find(item => item.event === "session.created");
	return frame?.data["session.created"].id;
}

test("本地桥：Siri 文字请求 → mock 模型 → 千问 SSE；追问带上前文", async t => {
	const model = await startMockModel((request, res) => {
		const last = request.body.messages.at(-1)?.content;
		jsonReply(res, openaiReply(`收到：${typeof last === "string" ? last : "图片"}`));
	});
	t.after(() => model.close());
	const env = await startTestBridge({ settings: relaySettings(model) });
	t.after(() => env.close());

	const first = await env.request({
		method: "POST",
		path: "/v1/sessions/responses",
		headers: { "content-type": "application/json", "user-agent": SIRI_UA },
		body: JSON.stringify(siriBody([{ type: "text", text: "嘿Siri你好" }])),
	});
	assert.equal(first.status, 200, first.body.slice(0, 300));
	assert.match(first.headers["content-type"], /text\/event-stream/);
	const firstDecoded = decodeSiriSse(first.body);
	assert.equal(firstDecoded.json.content, "收到：你好");
	assert.equal(firstDecoded.json.summary, "你好");
	assert.equal(model.requests.length, 1);
	assert.equal(model.requests[0].url, "/v1/chat/completions");
	assert.equal(model.requests[0].headers.authorization, "Bearer test-key");
	assert.equal(model.requests[0].body.model, "mock-model");
	assert.equal(model.requests[0].body.messages.at(-1).content, "你好");

	const sessionId = sessionIdOf(first.body);
	assert.match(sessionId, /^sess_[0-9a-f-]{36}$/);
	const followUp = await env.request({
		method: "POST",
		path: `/v1/sessions/${sessionId}/responses`,
		headers: { "content-type": "application/json", "user-agent": SIRI_UA },
		body: JSON.stringify({
			input: [{ type: "message", message: { role: "user", content: [{ type: "text", text: "再见" }] } }],
			configuration: { response_configuration_group_id: "siri.multimodal.noRTI" },
			response_format: { json_schema: { content_property: "content" } },
		}),
	});
	assert.equal(followUp.status, 200);
	assert.equal(decodeSiriSse(followUp.body).json.content, "收到：再见");
	assert.equal(model.requests.length, 2);
	const messages = model.requests[1].body.messages;
	assert.deepEqual(
		messages.slice(1).map(item => [item.role, item.content]),
		[
			["user", "你好"],
			["assistant", "收到：你好"],
			["user", "再见"],
		],
	);
});

test("本地桥：认不出的请求和未命中路径都透传，不调用模型", async t => {
	const forwarded = [];
	const env = await startTestBridge({
		forwardRequest: async (req, res, options) => {
			const chunks = [];
			if (options.body !== undefined) chunks.push(options.body);
			else for await (const chunk of req) chunks.push(chunk);
			forwarded.push({ url: req.url, host: options.hostname, body: Buffer.concat(chunks).toString("utf8") });
			res.writeHead(200, { "content-type": "text/plain" });
			res.end("forwarded");
		},
	});
	t.after(() => env.close());

	const unknownPath = await env.request({ method: "GET", path: "/something-else" });
	assert.equal(unknownPath.status, 200);
	assert.equal(unknownPath.body, "forwarded");
	assert.equal(forwarded[0].host, "prod-yabuli.qianwen.com");

	const badBody = await env.request({
		method: "POST",
		path: "/v1/sessions/responses",
		headers: { "content-type": "application/json", "user-agent": SIRI_UA },
		body: "not json",
	});
	assert.equal(badBody.status, 200);
	assert.equal(badBody.body, "forwarded");
	assert.equal(forwarded[1].body, "not json");
});

test("本地桥：账号接口和设置面板（含入口跳转 / 令牌）走上游 web 逻辑", async t => {
	const env = await startTestBridge({ settings: { Provider: "relay", RelayURL: "http://127.0.0.1:1/v1", RelayModel: "mock-model", RelayKey: "relay-test-key-123456789" } });
	t.after(() => env.close());

	const jwtPayload = Buffer.from(JSON.stringify({ sub: "user-123" })).toString("base64url");
	const account = await env.request({
		host: OPENAI,
		method: "GET",
		path: "/gateway/oauth2/me",
		headers: { authorization: `Bearer h.${jwtPayload}.s` },
	});
	assert.equal(account.status, 200);
	const accountJson = JSON.parse(account.body);
	assert.equal(accountJson.id, "user-123");
	assert.equal(accountJson.name, "mock-model");

	const entry = await env.request({ host: OPENAI, method: "GET", path: "/gateway/oauth/banned" });
	assert.equal(entry.status, 302);
	const location = entry.headers.location;
	assert.match(location, /^https:\/\/oauth2-open\.qianwen\.com\/siri-llm\/\?t=[0-9a-f]+$/);
	const token = new URL(location).searchParams.get("t");

	const page = await env.request({ host: OPENAI, method: "GET", path: `/siri-llm/?t=${token}` });
	assert.equal(page.status, 200, page.body.slice(0, 200));
	assert.match(page.body, /Siri 大模型/);
	assert.match(page.body, /SiriLLM|siri-llm/);

	const state = await env.request({
		host: OPENAI,
		method: "POST",
		path: "/siri-llm/api/state",
		headers: { "content-type": "application/json", "x-siri-token": token, "sec-fetch-site": "same-origin" },
		body: "{}",
	});
	assert.equal(state.status, 200, state.body.slice(0, 300));
	const stateJson = JSON.parse(state.body);
	assert.equal(stateJson.ok, true);
	assert.ok(Array.isArray(stateJson.providers));
	assert.equal(stateJson.values.Provider, "relay");
	assert.equal(stateJson.secrets.RelayKey.hint, "rela…6789");
});

test("本地桥：创作（WritingTools）返回 body + 三条 refinements", async t => {
	const model = await startMockModel((request, res) => {
		jsonReply(res, openaiReply("这是一段正文。\n@@@\n改短一点\n正式一点\n口语一点"));
	});
	t.after(() => model.close());
	const env = await startTestBridge({ settings: relaySettings(model) });
	t.after(() => env.close());

	const response = await env.request({
		method: "POST",
		path: "/v1/sessions/responses",
		headers: { "content-type": "application/json", "user-agent": "WritingTools (iPhone - Version 27.3.0)" },
		body: JSON.stringify({
			input: [{ type: "message", message: { role: "user", content: [{ type: "text", text: "写一句产品介绍" }] } }],
			configuration: { response_configuration_group_id: "compose_none" },
			response_format: { json_schema: { content_property: "body" } },
		}),
	});
	assert.equal(response.status, 200, response.body.slice(0, 200));
	const json = decodeSiriSse(response.body).json;
	assert.equal(json.body, "这是一段正文。");
	assert.deepEqual(json.refinements, ["改短一点", "正式一点", "口语一点"]);
});

test("本地桥：视觉智能请求带图片并返回 Siri 文本", async t => {
	const fakePng = Buffer.alloc(33);
	fakePng.set([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52]);
	fakePng.writeUInt32BE(4, 16);
	fakePng.writeUInt32BE(4, 20);
	const model = await startMockModel((request, res) => jsonReply(res, openaiReply("图里是一张测试图片。")));
	t.after(() => model.close());
	const env = await startTestBridge({ settings: relaySettings(model) });
	t.after(() => env.close());

	const response = await env.request({
		method: "POST",
		path: "/v1/sessions/responses",
		headers: { "content-type": "application/json", "user-agent": "VisualIntelligence (iPhone - Version 27.3.0)" },
		body: JSON.stringify({
			input: [{
				type: "message",
				message: {
					role: "user",
					content: [{ type: "image_url", image_url: { url: `data:image/png;base64,${fakePng.toString("base64")}` } }],
				},
			}],
			configuration: { response_configuration_group_id: "siri.visualIntelligenceCamera" },
			response_format: { json_schema: { content_property: "content" } },
		}),
	});
	assert.equal(response.status, 200, response.body.slice(0, 200));
	assert.equal(decodeSiriSse(response.body).json.content, "图里是一张测试图片。");
	const sent = model.requests[0].body.messages.at(-1).content;
	assert.ok(Array.isArray(sent));
	assert.equal(sent[0].type, "image_url");
});

test("本地桥：画图工具调用 → 画图接口 → 本地图片 URL → 图片脚本返回字节", async t => {
	const fakePng = Buffer.alloc(33);
	fakePng.set([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52]);
	fakePng.writeUInt32BE(1024, 16);
	fakePng.writeUInt32BE(1024, 20);

	const model = await startMockModel((request, res) => {
		if (request.url.endsWith("/images/generations")) {
			jsonReply(res, { data: [{ b64_json: fakePng.toString("base64") }] });
			return;
		}
		jsonReply(res, {
			choices: [{
				finish_reason: "tool_calls",
				message: {
					role: "assistant",
					content: "好的，我来画。",
					tool_calls: [{
						id: "call_1",
						type: "function",
						function: { name: "generate_image", arguments: JSON.stringify({ prompt: "a cute cat", caption: "一只猫" }) },
					}],
				},
			}],
		});
	});
	t.after(() => model.close());
	const env = await startTestBridge({
		settings: { ...relaySettings(model), ImageProvider: "relay", ImageModel: "mock-image-model" },
	});
	t.after(() => env.close());

	const response = await env.request({
		method: "POST",
		path: "/v1/sessions/responses",
		headers: { "content-type": "application/json", "user-agent": SIRI_UA },
		body: JSON.stringify(siriBody([{ type: "text", text: "画一只猫" }])),
	});
	assert.equal(response.status, 200, response.body.slice(0, 200));
	assert.equal(model.requests.length, 2);
	assert.equal(model.requests[0].body.tools[0].function.name, "generate_image");
	assert.equal(model.requests[1].url, "/v1/images/generations");
	assert.equal(model.requests[1].body.model, "mock-image-model");
	assert.equal(model.requests[1].body.prompt, "a cute cat");
	const imageUrl = new RegExp(`https://${IMAGE_HOST.replaceAll(".", "\\.")}/yabuli/image-generation/prod/final/siri-llm/[0-9a-f]+\\.png`).exec(response.body)?.[0];
	assert.ok(imageUrl, "SSE 里应该出现本地图片 URL");
	const image = await env.request({ host: IMAGE_HOST, method: "GET", path: new URL(imageUrl).pathname });
	assert.equal(image.status, 200);
	assert.equal(image.headers["content-type"], "image/png");
	assert.deepEqual(image.raw, fakePng);
});
