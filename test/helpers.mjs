import fs from "node:fs";
import http from "node:http";
import https from "node:https";
import os from "node:os";
import path from "node:path";
import tls from "node:tls";
import { ensureCertificates } from "../src/certs.mjs";
import { DEFAULT_ARGUMENT, startBridge } from "../src/runtime.mjs";
import { KeyValueStore } from "../src/store.mjs";
import { SOURCE_BUNDLE_DIR } from "../src/paths.mjs";

export const quietLogger = { info() {}, warn() {}, error() {}, log() {} };

/**
 * 本地假模型上游。
 * @param {(request:{url:string,method:string,headers:object,body:any}, res:import('node:http').ServerResponse)=>void|Promise<void>} respond
 */
export async function startMockModel(respond) {
	const requests = [];
	const server = http.createServer(async (req, res) => {
		const chunks = [];
		for await (const chunk of req) chunks.push(chunk);
		const text = Buffer.concat(chunks).toString("utf8");
		const record = { url: req.url, method: req.method, headers: req.headers, body: text ? JSON.parse(text) : null };
		requests.push(record);
		await respond(record, res);
	});
	await new Promise(resolve => server.listen(0, "127.0.0.1", resolve));
	const port = server.address().port;
	return {
		url: `http://127.0.0.1:${port}`,
		requests,
		async close() {
			server.closeAllConnections?.();
			await new Promise(resolve => server.close(resolve));
		},
	};
}

/** @param {import('node:http').ServerResponse} res */
export function jsonReply(res, body, status = 200) {
	res.writeHead(status, { "content-type": "application/json" });
	res.end(JSON.stringify(body));
}

/** @param {string} content */
export const openaiReply = content => ({ choices: [{ message: { role: "assistant", content } }] });

/** @param {object[]} [content] */
export const siriBody = content => ({
	input: [{ type: "message", message: { role: "user", content: content ?? [{ type: "text", text: "你好" }] } }],
	configuration: { response_configuration_group_id: "siri.multimodal.noRTI" },
	response_format: { json_schema: { content_property: "content" } },
});

/**
 * 起一个本地隧道服务，使用自签 CA 在随机端口测试。
 * @param {{settings?:Record<string,string>,forwardRequest?:Function}} [options]
 */
export async function startTestBridge({ settings = {}, forwardRequest } = {}) {
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), "siriaiultra-test-"));
	const certDir = path.join(dir, "certs");
	const certs = ensureCertificates(certDir);
	const store = new KeyValueStore(path.join(dir, "store"));
	if (Object.keys(settings).length > 0) store.write(JSON.stringify(settings), "SiriLLMSettings");
	const bridge = await startBridge({
		port: 0,
		cert: certs.serverCert,
		key: certs.serverKey,
		storeDir: path.join(dir, "store"),
		bundleDir: SOURCE_BUNDLE_DIR,
		argument: DEFAULT_ARGUMENT,
		logger: quietLogger,
		...(forwardRequest ? { forwardRequest } : {}),
	});
	const caPem = fs.readFileSync(certs.caCert, "utf8");
	return {
		dir,
		certDir,
		certs,
		store,
		bridge,
		port: bridge.port,
		request: options => requestLocal({ port: bridge.port, caPem, ...options }),
		async close() {
			bridge.server.closeAllConnections?.();
			await bridge.close();
			fs.rmSync(dir, { recursive: true, force: true });
		},
	};
}

/**
 * 在测试里发 HTTPS 请求。servername 用千问主机名，连接的是 127.0.0.1 的随机端口。
 * @param {{port:number,caPem:string,host?:string,method?:string,path:string,headers?:Record<string,string>,body?:string|Buffer}} options
 */
export function requestLocal({ port, caPem, host = "prod-yabuli.qianwen.com", method = "GET", path: reqPath, headers = {}, body }) {
	const payload = body === undefined ? undefined : Buffer.isBuffer(body) ? body : Buffer.from(body);
	const allHeaders = { host, ...headers };
	if (payload) allHeaders["content-length"] = String(payload.length);
	return new Promise((resolve, reject) => {
		const req = https.request(
			{
				host: "127.0.0.1",
				port,
				method,
				path: reqPath,
				headers: allHeaders,
				servername: host,
				ca: caPem,
				rejectUnauthorized: true,
				checkServerIdentity: (_hostname, cert) => tls.checkServerIdentity(host, cert),
				agent: false,
			},
			res => {
				const chunks = [];
				res.on("data", chunk => chunks.push(chunk));
				res.on("end", () => {
					const raw = Buffer.concat(chunks);
					resolve({ status: res.statusCode, headers: res.headers, body: raw.toString("utf8"), raw });
				});
			},
		);
		req.on("error", reject);
		if (payload) req.write(payload);
		req.end();
	});
}

/**
 * 把上游的 SSE 解析出来，拼出 delta JSON。
 * @param {string} raw
 */
export function decodeSiriSse(raw) {
	const frames = raw
		.split("\n\n")
		.filter(Boolean)
		.map(block => {
			const lines = block.split("\n");
			return { event: lines[0].replace(/^event: /, ""), data: JSON.parse(lines[1].replace(/^data: /, "")) };
		});
	const deltaEvent = "session.response.choices[].items[].message.content[].text.value.delta";
	const text = frames
		.filter(frame => frame.event === deltaEvent)
		.map(frame => frame.data[deltaEvent].delta)
		.join("");
	return { frames, text, json: text ? JSON.parse(text) : null };
}

export const relaySettings = (upstream, model = "mock-model") => ({
	Provider: "relay",
	RelayURL: `${upstream.url}/v1`,
	RelayKey: "test-key",
	RelayModel: model,
	RelayFormat: "openai",
});
