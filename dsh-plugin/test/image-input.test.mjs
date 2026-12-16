import assert from "node:assert/strict";
import { test } from "node:test";
import { contentFromMessage, latestUserContent } from "../index.js";

const IMG = "data:image/jpeg;base64,QUJDRA==";

test("桥梁把 Siri 最后一条 user 消息里的截图和文字按原顺序交给 DSH", () => {
	const body = {
		messages: [
			{ role: "user", content: [{ type: "text", text: "旧消息" }, { type: "image_url", image_url: { url: "data:image/png;base64,AAAA" } }] },
			{ role: "assistant", content: "旧回答" },
			{ role: "user", content: [{ type: "text", text: " 你看看我屏幕里有啥 " }, { type: "image_url", image_url: { url: IMG } }] },
		],
	};
	const content = latestUserContent(body);
	assert.deepEqual(content, [
		{ type: "text", text: "你看看我屏幕里有啥" },
		{ type: "image", mediaType: "image/jpeg", data: "QUJDRA==", name: "Siri screenshot" },
	]);
});

test("只有截图没有文字也能交给 DSH；input_image 与 image/jpg 写法也能识别", () => {
	assert.deepEqual(latestUserContent({ messages: [{ role: "user", content: [{ type: "image_url", image_url: { url: IMG } }] }] }), [
		{ type: "image", mediaType: "image/jpeg", data: "QUJDRA==", name: "Siri screenshot" },
	]);
	assert.deepEqual(contentFromMessage([{ type: "input_image", image_url: "data:image/jpg;base64,QUJDRA==" }]), [
		{ type: "image", mediaType: "image/jpeg", data: "QUJDRA==", name: "Siri screenshot" },
	]);
});

test("字符串 content、空消息与未知块不会变成无效的 DSH prompt", () => {
	assert.deepEqual(contentFromMessage(" 你好 "), [{ type: "text", text: "你好" }]);
	assert.deepEqual(contentFromMessage("   "), []);
	assert.deepEqual(contentFromMessage([{ type: "image_url", image_url: { url: "https://example.com/a.png" } }]), []);
	assert.deepEqual(latestUserContent({}), []);
});
