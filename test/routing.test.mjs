import assert from "node:assert/strict";
import { test } from "node:test";
import { classifyRequest, hostnameOf } from "../src/runtime.mjs";

test("hostnameOf：处理端口、大小写和 IPv6 方括号", () => {
	assert.equal(hostnameOf("Prod-Yabuli.Qianwen.com:443"), "prod-yabuli.qianwen.com");
	assert.equal(hostnameOf("prod-yabuli.qianwen.com"), "prod-yabuli.qianwen.com");
	assert.equal(hostnameOf("[::1]:443"), "::1");
});

test("classifyRequest：复制上游 sgmodule 的五组路由，不认识的不接管", () => {
	assert.equal(classifyRequest("prod-yabuli.qianwen.com", "/v1/sessions/responses")?.kind, "request");
	assert.equal(classifyRequest("prod-yabuli.qianwen.com", "/v1/sessions/sess_abc/responses?x=1")?.kind, "request");
	assert.equal(classifyRequest("prod-yabuli.qianwen.com", "/v1/sessions")?.kind, undefined);
	assert.equal(classifyRequest("oauth2-open.qianwen.com", "/gateway/oauth2/me?x=1")?.kind, "account");
	assert.equal(classifyRequest("oauth2-open.qianwen.com", "/gateway/oauth/banned?x=1")?.kind, "web");
	assert.equal(classifyRequest("oauth2-open.qianwen.com", "/siri-llm/api/save")?.kind, "web");
	assert.equal(classifyRequest("oauth2-open.qianwen.com", "/siri-llm-not-ours/x")?.kind, undefined);
	assert.equal(classifyRequest("yabuli-sh-prod.oss-cn-shanghai.aliyuncs.com", "/yabuli/image-generation/prod/final/siri-llm/abcdef0123.png")?.kind, "image");
	assert.equal(classifyRequest("yabuli-sh-prod.oss-cn-shanghai.aliyuncs.com", "/yabuli/image-generation/prod/final/other/abcdef0123.png")?.kind, undefined);
	assert.equal(classifyRequest("example.com", "/v1/sessions/responses")?.kind, undefined);
});
