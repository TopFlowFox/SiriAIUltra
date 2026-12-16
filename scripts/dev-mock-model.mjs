#!/usr/bin/env node
/**
 * 本地假模型，用于不花钱地把整条链路跑通。
 * 用法：node scripts/dev-mock-model.mjs [端口，默认 18080]
 * 然后在设置面板里选手动中转：地址 http://127.0.0.1:18080/v1，模型任意，Key 任意。
 */
import http from "node:http";

const port = Number(process.argv[2] ?? 18080);
const server = http.createServer(async (req, res) => {
	const chunks = [];
	for await (const chunk of req) chunks.push(chunk);
	const raw = Buffer.concat(chunks).toString("utf8");
	let body = {};
	try {
		body = raw ? JSON.parse(raw) : {};
	} catch {
		// 假模型不处理格式错误。
	}
	const reply = (status, payload) => {
		res.writeHead(status, { "Content-Type": "application/json; charset=utf-8" });
		res.end(JSON.stringify(payload));
	};
	if (req.method === "POST" && req.url === "/v1/chat/completions") {
		const messages = Array.isArray(body.messages) ? body.messages : [];
		const last = [...messages].reverse().find(message => message.role === "user");
		const content = typeof last?.content === "string" ? last.content : "（没有收到文字）";
		const answer = `SiriAIUltra 本地假模型收到了：${content}`;
		console.log(`[mock-model] ${new Date().toISOString()} chat model=${body.model ?? ""} answer=${answer}`);
		reply(200, { choices: [{ message: { role: "assistant", content: answer } }] });
		return;
	}
	if (req.method === "GET" && req.url === "/v1/models") {
		reply(200, { data: [{ id: "mock-model" }] });
		return;
	}
	reply(404, { error: { message: "dev-mock-model only implements /v1/chat/completions" } });
});

server.listen(port, "127.0.0.1", () => {
	console.log(`SiriAIUltra mock model: http://127.0.0.1:${port}/v1`);
	console.log("设置面板里选中转：地址 http://127.0.0.1:%d/v1，模型 mock-model，Key 随便可留空。", port);
});
