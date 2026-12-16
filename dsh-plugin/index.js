import { randomBytes, randomUUID, timingSafeEqual } from "node:crypto";
import { chmodSync, mkdirSync, readFileSync, renameSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";

export const name = "siriaiultra-dsh-bridge";
export const inject = ["webServer", "sessionController", "workspaceRegistry"];

const API_PREFIX = "/api/siriaiultra";
const UI_PREFIX = "/api/siriaiultra-ui";
const CONTROL_PANEL_URL = "https://oauth2-open.qianwen.com/gateway/oauth/banned";
const BRIDGE_PROTOCOL = 1;
const DEFAULT_WAIT_MS = 100_000;
// The Swift TLS front door allows 16 MB request bodies. Siri screenshots
// travel here as base64 data URLs, so the bridge must accept the same size.
const MAX_BODY_BYTES = 16 * 1024 * 1024;
const MAX_TEXT_CHARS = 60_000;
const IMAGE_TYPES = new Set(["image/png", "image/jpeg", "image/webp", "image/gif"]);

let packageVersion = "0.0.0";
try {
	const projectVersion = readFileSync(new URL("../VERSION", import.meta.url), "utf8").trim();
	if (projectVersion) packageVersion = projectVersion;
	else throw new Error("empty VERSION");
} catch {
	try {
		packageVersion = JSON.parse(readFileSync(new URL("./package.json", import.meta.url), "utf8")).version ?? packageVersion;
	} catch {}
}

function sendJson(res, status, value) {
	if (res.headersSent) return;
	const body = JSON.stringify(value);
	res.statusCode = status;
	res.setHeader("Content-Type", "application/json; charset=utf-8");
	res.setHeader("Cache-Control", "no-store");
	res.setHeader("X-Content-Type-Options", "nosniff");
	res.setHeader("Content-Length", Buffer.byteLength(body));
	res.end(body);
}

function readBody(req, limit = MAX_BODY_BYTES) {
	return new Promise((resolve, reject) => {
		const chunks = [];
		let size = 0;
		req.on("data", chunk => {
			size += chunk.length;
			if (size > limit) {
				reject(Object.assign(new Error("请求内容太大"), { statusCode: 413 }));
				req.destroy();
				return;
			}
			chunks.push(chunk);
		});
		req.on("end", () => resolve(Buffer.concat(chunks).toString("utf8")));
		req.on("error", reject);
	});
}

/** Convert one OpenAI-style image data URL into the image part DSH's prompt API accepts. */
function imagePartFromUrl(url) {
	if (typeof url !== "string") return null;
	const match = /^data:([^;,]+);base64,([\s\S]+)$/.exec(url);
	if (!match) return null;
	let mediaType = match[1].trim().toLowerCase();
	if (mediaType === "image/jpg" || mediaType === "image/pjpeg") mediaType = "image/jpeg";
	if (!IMAGE_TYPES.has(mediaType)) return null;
	const data = match[2].replace(/\s+/g, "");
	return data ? { type: "image", mediaType, data, name: "Siri screenshot" } : null;
}

/** Keep the final user's text and image parts in order. DSH owns the conversation memory. */
export function contentFromMessage(content) {
	if (typeof content === "string") return content.trim() ? [{ type: "text", text: content.trim() }] : [];
	if (!Array.isArray(content)) return [];
	const parts = [];
	for (const part of content) {
		if (typeof part === "string") {
			if (part.trim()) parts.push({ type: "text", text: part.trim() });
			continue;
		}
		if (part && (part.type === "text" || part.type === "input_text") && typeof part.text === "string") {
			if (part.text.trim()) parts.push({ type: "text", text: part.text.trim() });
			continue;
		}
		if (part && (part.type === "image_url" || part.type === "input_image")) {
			const url = typeof part.image_url === "string" ? part.image_url : part.image_url?.url;
			const image = imagePartFromUrl(url);
			if (image) parts.push(image);
		}
	}
	return parts;
}

export function latestUserContent(body) {
	if (!Array.isArray(body?.messages)) return [];
	for (let i = body.messages.length - 1; i >= 0; i -= 1) {
		if (body.messages[i]?.role === "user") return contentFromMessage(body.messages[i].content);
	}
	return [];
}

function assistantText(record) {
	const event = record?.event ?? record;
	if (event?.type !== "assistant/message") return "";
	const content = event?.data?.message?.content;
	if (typeof content === "string") return content.trim();
	if (!Array.isArray(content)) return "";
	return content
		.filter(block => block?.type === "text" && typeof block.text === "string")
		.map(block => block.text)
		.join("")
		.trim();
}

/** wait returns newest-first; the last complete assistant message is the final answer. */
function pickReply(records) {
	if (!Array.isArray(records)) return "";
	for (const record of records) {
		const text = assistantText(record);
		if (text) return text;
	}
	return "";
}

function isMissingSession(error) {
	const name = error?.constructor?.name ?? "";
	const code = String(error?.code ?? "");
	const message = String(error?.message ?? error ?? "");
	return name === "ApiSessionNotFound" || /session\/not-?found/i.test(code) || /\b(not found|does not exist)\b|不存在|找不到.*会话/i.test(message);
}

function writeDiscoveryFile(path, state) {
	mkdirSync(dirname(path), { recursive: true });
	const temporary = `${path}.${process.pid}.tmp`;
	writeFileSync(temporary, JSON.stringify(state, null, 2) + "\n", { mode: 0o600 });
	chmodSync(temporary, 0o600);
	renameSync(temporary, path);
	chmodSync(path, 0o600);
}

function readPreviousState(path) {
	try {
		const value = JSON.parse(readFileSync(path, "utf8"));
		if (value && typeof value === "object") return value;
	} catch {}
	return {};
}

function normalizeTimeout(value) {
	const parsed = Number(value);
	if (!Number.isFinite(parsed)) return DEFAULT_WAIT_MS;
	return Math.max(5_000, Math.min(DEFAULT_WAIT_MS, Math.floor(parsed)));
}

function cleanError(error) {
	if (error?.name === "TimeoutError" || error?.name === "AbortError") return "DeepSeek Harness 处理超时。";
	return String(error?.message ?? error ?? "DeepSeek Harness 请求失败");
}

export function apply(ctx) {
	const dshHome = process.env.DSH_HOME || join(homedir(), ".dsh");
	const discoveryPath = join(dshHome, "siriaiultra-bridge.json");
	const workspace = join(dshHome, "siriaiultra-workspace");
	const previous = readPreviousState(discoveryPath);
	let token = typeof previous.token === "string" && previous.token.length >= 32
		? previous.token
		: randomBytes(24).toString("hex");
	let sessionId = typeof previous.sessionId === "string" && previous.sessionId ? previous.sessionId : null;
	let backend = previous.backend === "direct" ? "direct" : "harness";
	let queueTail = Promise.resolve();
	let queueDepth = 0;
	let busy = false;
	let lastAskedAt = null;
	let lastError = null;

	function discoveryPayload(origin) {
		return {
			bridge: "siriaiultra",
			protocol: BRIDGE_PROTOCOL,
			version: packageVersion,
			origin,
			baseUrl: origin + API_PREFIX,
			v1Url: origin + API_PREFIX + "/v1",
			token,
			sessionId,
			backend,
			workspace,
			profile: process.env.DSH_PROFILE ?? null,
			pid: process.pid,
			updatedAt: Date.now(),
		};
	}

	function publishDiscovery() {
		try {
			const origin = ctx.webServer.getOrigin().replace(/\/+$/, "");
			writeDiscoveryFile(discoveryPath, discoveryPayload(origin));
			return true;
		} catch (error) {
			console.error(`[siriaiultra-dsh-bridge] 写发现文件失败：${cleanError(error)}`);
			return false;
		}
	}

	function authorized(req) {
		const header = req.headers.authorization;
		const given = Buffer.from(typeof header === "string" ? header : "");
		const expected = Buffer.from(`Bearer ${token}`);
		return given.length === expected.length && timingSafeEqual(given, expected);
	}

	function setBackend(value) {
		if (value !== "harness" && value !== "direct") {
			throw Object.assign(new Error("backend 只能是 harness 或 direct。"), { statusCode: 400 });
		}
		const previousBackend = backend;
		backend = value;
		if (!publishDiscovery()) {
			backend = previousBackend;
			throw Object.assign(new Error("写入桥接状态失败。"), { statusCode: 500 });
		}
		console.log(`[siriaiultra-dsh-bridge] backend=${backend}`);
		return backend;
	}

	function safeState() {
		return {
			ok: true,
			bridge: "siriaiultra",
			protocol: BRIDGE_PROTOCOL,
			version: packageVersion,
			backend,
			sessionId,
			hasSession: Boolean(sessionId),
			busy,
			queued: queueDepth,
			lastAskedAt,
			lastError,
			controlPanelUrl: CONTROL_PANEL_URL,
		};
	}

	async function createSession() {
		mkdirSync(workspace, { recursive: true });
		const created = await ctx.sessionController.create({ cwd: workspace });
		sessionId = created.sessionId;
		publishDiscovery();
		return sessionId;
	}

	async function stateOf(id, signal) {
		try {
			return await ctx.sessionController.state({ sessionId: id }, signal);
		} catch (error) {
			if (!isMissingSession(error)) throw error;
			return null;
		}
	}

	async function existingOrCreate(signal) {
		if (sessionId) {
			if (ctx.workspaceRegistry.archivedSessionIds.includes(sessionId)) {
				sessionId = null;
				publishDiscovery();
			}
		}
		if (sessionId) {
			const state = await stateOf(sessionId, signal);
			if (state) return { id: sessionId, cursor: state.cursor };
			sessionId = null;
			publishDiscovery();
		}
		const id = await createSession();
		const state = await stateOf(id, signal);
		if (!state) throw new Error("新建的 DeepSeek Harness 会话马上查不到了。");
		return { id, cursor: state.cursor };
	}

	async function cancelQuietly(id) {
		try {
			await ctx.sessionController.cancel({ sessionId: id });
		} catch {}
	}

	/** One prompt at a time, always in the same DSH Session. */
	async function askHarness(content, waitMs) {
		const controller = new AbortController();
		const timer = setTimeout(() => controller.abort(), waitMs);
		const signal = controller.signal;
		let session = null;
		try {
			session = await existingOrCreate(signal);
			let before = session.cursor;
			try {
				await ctx.sessionController.prompt({
					requestId: randomUUID(),
					sessionId: session.id,
					mode: "queue",
					content,
				}, signal);
			} catch (error) {
				if (!isMissingSession(error)) throw error;
				// 会话被 Harness 清掉了：建一个新的再问一次。
				sessionId = null;
				publishDiscovery();
				session = await existingOrCreate(signal);
				before = session.cursor;
				await ctx.sessionController.prompt({
					requestId: randomUUID(),
					sessionId: session.id,
					mode: "queue",
					content,
				}, signal);
			}

			const deadline = Date.now() + waitMs;
			for (;;) {
				const remaining = deadline - Date.now();
				if (remaining <= 0) throw Object.assign(new Error("DeepSeek Harness 处理超时。"), { timeout: true });
				const value = await ctx.sessionController.wait({
					sessionId: session.id,
					afterSeq: before,
					timeoutMs: Math.max(1, Math.min(remaining, 25_000)),
					maxMessages: 8,
				}, signal);
				if (value.reason === "input-required") {
					await cancelQuietly(session.id);
					throw new Error("DeepSeek Harness 正在等待审批或提问，请到 Harness 处理后再问。");
				}
				if (value.reason === "idle") {
					const reply = pickReply(value.output?.records);
					if (reply) return reply;
					// State can transition to idle before our prompt has started running.
					if (Date.now() < deadline) {
						await new Promise(resolve => setTimeout(resolve, 60));
						continue;
					}
					throw new Error("DeepSeek Harness 没有返回文字内容。");
				}
				// timeout: wait again until the shared deadline
			}
		} catch (error) {
			if (session?.id && (error?.timeout || signal.aborted)) await cancelQuietly(session.id);
			throw error;
		} finally {
			clearTimeout(timer);
		}
	}

	function enqueueAsk(content, waitMs) {
		queueDepth += 1;
		const result = queueTail.then(async () => {
			busy = true;
			lastAskedAt = Date.now();
			try {
				const reply = await askHarness(content, waitMs);
				lastError = null;
				return reply;
			} catch (error) {
				lastError = cleanError(error);
				throw error;
			} finally {
				busy = false;
			}
		});
		queueTail = result.then(() => {}, () => {}).finally(() => { queueDepth -= 1; });
		return result;
	}

	async function handle(req, res) {
		try {
			const pathname = (req.url ?? "").split("?")[0];
			const route = pathname.slice(API_PREFIX.length) || "/";

			if (!authorized(req)) {
				return sendJson(res, 401, { ok: false, error: "SiriAIUltra 桥接令牌不对。" });
			}

			if (route === "/status" && req.method === "GET") {
				return sendJson(res, 200, {
					ok: true,
					bridge: "siriaiultra",
					protocol: BRIDGE_PROTOCOL,
					version: packageVersion,
					backend,
					sessionId,
					hasSession: Boolean(sessionId),
					busy,
					queued: queueDepth,
					lastAskedAt,
					lastError,
				});
			}

			if (route === "/backend" && req.method === "POST") {
				try {
					const body = JSON.parse(await readBody(req));
					return sendJson(res, 200, { ok: true, backend: setBackend(body?.backend) });
				} catch (error) {
					return sendJson(res, error.statusCode ?? 400, { ok: false, error: cleanError(error) });
				}
			}

			if (route === "/v1/models" && req.method === "GET") {
				return sendJson(res, 200, {
					object: "list",
					data: [{ id: "siriaiultra-harness", object: "model", created: 0, owned_by: "deepseek-harness" }],
				});
			}

			if (route === "/v1/chat/completions" && req.method === "POST") {
				let raw;
				try {
					raw = await readBody(req);
				} catch (error) {
					return sendJson(res, error.statusCode ?? 400, { error: { message: error.message } });
				}
				let body;
				try {
					body = JSON.parse(raw);
				} catch {
					return sendJson(res, 400, { error: { message: "请求体不是合法 JSON。" } });
				}
				const content = latestUserContent(body);
				if (!content.length) return sendJson(res, 400, { error: { message: "没有找到用户消息。" } });
				const textLength = content.reduce((sum, part) => sum + (part.type === "text" ? part.text.length : 0), 0);
				if (textLength > MAX_TEXT_CHARS) return sendJson(res, 413, { error: { message: "用户消息太长，超过 60000 字。" } });
				if (body?.stream === true) return sendJson(res, 400, { error: { message: "SiriAIUltra 桥接目前只支持非流式回复。" } });

				const waitMs = normalizeTimeout(body?.siriaiultra_timeout_ms);
				try {
					const reply = await enqueueAsk(content, waitMs);
					return sendJson(res, 200, {
						id: `chatcmpl-${randomUUID()}`,
						object: "chat.completion",
						created: Math.floor(Date.now() / 1000),
						model: "siriaiultra-harness",
						choices: [{ index: 0, message: { role: "assistant", content: reply }, finish_reason: "stop" }],
						usage: { prompt_tokens: 0, completion_tokens: 0, total_tokens: 0 },
					});
				} catch (error) {
					const message = cleanError(error);
					console.error(`[siriaiultra-dsh-bridge] ask failed: ${message}`);
					return sendJson(res, 502, { error: { message } });
				}
			}

			return sendJson(res, 404, { ok: false, error: "Not found" });
		} catch (error) {
			console.error(`[siriaiultra-dsh-bridge] route error: ${cleanError(error)}`);
			return sendJson(res, 500, { ok: false, error: cleanError(error) });
		}
	}

	/** 给 DSH 设置页用；这个路由沿用 DSH 自己的同源登录保护，不需要桥接令牌。 */
	async function handleUi(req, res) {
		try {
			const pathname = (req.url ?? "").split("?")[0];
			const route = pathname.slice(UI_PREFIX.length) || "/";
			if (route === "/state" && req.method === "GET") {
				return sendJson(res, 200, safeState());
			}
			if (route === "/backend" && req.method === "POST") {
				let body;
				try {
					body = JSON.parse(await readBody(req));
				} catch {
					return sendJson(res, 400, { ok: false, error: "请求体不是合法 JSON。" });
				}
				try {
					return sendJson(res, 200, { ok: true, backend: setBackend(body?.backend) });
				} catch (error) {
					return sendJson(res, error.statusCode ?? 400, { ok: false, error: cleanError(error) });
				}
			}
			return sendJson(res, 404, { ok: false, error: "Not found" });
		} catch (error) {
			console.error(`[siriaiultra-dsh-bridge] ui route error: ${cleanError(error)}`);
			return sendJson(res, 500, { ok: false, error: cleanError(error) });
		}
	}

	ctx.effect(() => {
		const disposeRoute = ctx.webServer.register({
			kind: "prefix",
			path: API_PREFIX,
			auth: "anonymous",
			handler: handle,
		});
		const disposeUiRoute = ctx.webServer.register({
			kind: "prefix",
			path: UI_PREFIX,
			handler: handleUi,
		});
		let retry = null;
		if (!publishDiscovery()) {
			let attempts = 0;
			retry = setInterval(() => {
				attempts += 1;
				if (publishDiscovery() || attempts >= 50) clearInterval(retry);
			}, 100);
		}
		return () => {
			if (retry) clearInterval(retry);
			disposeRoute();
			disposeUiRoute();
		};
	});
}
