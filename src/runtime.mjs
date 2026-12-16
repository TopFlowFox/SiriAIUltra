import fs from "node:fs";
import https from "node:https";
import dns from "node:dns/promises";
import { ARGUMENTS } from "../第三方源码/siri-llm/src/arguments.mjs";
import {
	ACCOUNT_PATH,
	ENTRY_PATH,
	IMAGE_HOST,
	IMAGE_LOCAL_PATTERN,
	MANAGED_HOSTNAMES,
	OAUTH_HOST,
	PANEL_PATH,
	SIRI_HOST,
	SIRI_REQUEST_PATTERN,
} from "./constants.mjs";
import { BundleHost } from "./shim.mjs";

const BODY_LIMIT = 16 * 1024 * 1024;
const BUNDLE_TIMEOUTS = {
	"SiriLLM.request.js": 125_000,
	"SiriLLM.web.js": 75_000,
	"SiriLLM.account.js": 35_000,
	"SiriLLM.image.js": 35_000,
};

export const DEFAULT_ARGUMENT = JSON.stringify(Object.fromEntries(ARGUMENTS.map(({ name, value }) => [name, value])));

export class PayloadTooLargeError extends Error {}

/**
 * 按上游 Siri.LLM.sgmodule 的 pattern 路由：只有命中的路径才交给脚本；
 * 同一主机下的其他路径仍然透传给真正的千问服务器。
 * @param {string} hostname
 * @param {string} pathWithQuery
 */
export function classifyRequest(hostname, pathWithQuery) {
	const host = String(hostname ?? "").toLowerCase().replace(/\.$/, "");
	if (!MANAGED_HOSTNAMES.includes(host)) return null;
	let parsed;
	try {
		parsed = new URL(pathWithQuery, `https://${host}`);
	} catch {
		return null;
	}
	const path = `${parsed.pathname}${parsed.search}`;
	if (host === SIRI_HOST && SIRI_REQUEST_PATTERN.test(path)) return { kind: "request", bundle: "SiriLLM.request.js", host };
	if (host === OAUTH_HOST && parsed.pathname === ACCOUNT_PATH) return { kind: "account", bundle: "SiriLLM.account.js", host };
	if (host === OAUTH_HOST && (parsed.pathname === ENTRY_PATH || parsed.pathname.startsWith(PANEL_PATH))) return { kind: "web", bundle: "SiriLLM.web.js", host };
	if (host === IMAGE_HOST && IMAGE_LOCAL_PATTERN.test(path)) return { kind: "image", bundle: "SiriLLM.image.js", host };
	return null;
}

/** @param {import('node:http').IncomingHttpHeaders} headers */
function flattenHeaders(headers) {
	const result = {};
	for (const [name, value] of Object.entries(headers)) {
		if (value === undefined) continue;
		result[name] = Array.isArray(value) ? value.join(", ") : String(value);
	}
	return result;
}

/** @param {string} hostname */
export function hostnameOf(hostHeader) {
	const raw = String(hostHeader ?? "").trim().toLowerCase();
	if (raw.startsWith("[")) return raw.slice(1, raw.indexOf("]"));
	return raw.replace(/:\d+$/, "").replace(/\.$/, "");
}

/**
 * @param {import('node:http').IncomingMessage} req
 * @param {number} limit
 * @returns {Promise<Buffer>}
 */
export function readBody(req, limit = BODY_LIMIT) {
	return new Promise((resolve, reject) => {
		const chunks = [];
		let size = 0;
		req.on("data", chunk => {
			size += chunk.length;
			if (size > limit) {
				reject(new PayloadTooLargeError(`请求体超过 ${limit} 字节`));
				req.destroy();
				return;
			}
			chunks.push(chunk);
		});
		req.on("end", () => resolve(Buffer.concat(chunks)));
		req.on("error", reject);
	});
}

/**
 * 返回响应骨架。上游的脚本输出和本地直接返回的少数响应共用。
 * @param {import('node:http').ServerResponse} res
 * @param {{status?:number,headers?:Record<string,string>,body?:string|Uint8Array|Buffer}} response
 */
function sendResponse(res, response) {
	const headers = { ...(response.headers ?? {}) };
	// 由 Node 重新算长度，避免上游传来的字符串长度和实际字节数不一致。
	for (const name of Object.keys(headers)) if (name.toLowerCase() === "content-length") delete headers[name];
	const body = response.body ?? "";
	res.writeHead(response.status ?? 200, headers);
	res.end(body);
}

/** @param {import('node:http').ServerResponse} res @param {number} status @param {string} text */
function sendText(res, status, text) {
	if (res.headersSent) {
		res.end();
		return;
	}
	res.writeHead(status, { "Content-Type": "text/plain; charset=utf-8", "Cache-Control": "no-store" });
	res.end(text);
}

/**
 * Node 的普通 HTTPS 请求默认尊重 /etc/hosts；这里需要绕过自己写入的 hosts，
 * 直接问 DNS 要真实的千问服务器地址。dns.resolve* 不读 hosts。
 */
function createUpstreamLookup(addresses) {
	const list = addresses.map(address => ({ address, family: address.includes(":") ? 6 : 4 }));
	return (hostname, options, callback) => {
		if (options?.all) callback(null, list);
		else callback(null, list[0].address, list[0].family);
	};
}

/** @type {Map<string,{at:number,addresses:string[]}>} */
const dnsCache = new Map();
const DNS_TTL = 5 * 60 * 1000;

/** @param {string} hostname */
async function resolveUpstream(hostname) {
	const now = Date.now();
	const cached = dnsCache.get(hostname);
	if (cached && now - cached.at < DNS_TTL) return cached.addresses;
	const addresses = [];
	for (const fn of [dns.resolve4, dns.resolve6]) {
		try {
			addresses.push(...(await fn(hostname)));
		} catch {
			// 某种记录不存在时继续试另一种。
		}
	}
	if (addresses.length === 0) throw new Error(`解析不到 ${hostname} 的真实地址`);
	dnsCache.set(hostname, { at: now, addresses });
	return addresses;
}

const HOP_BY_HOP = /^(?:connection|proxy-connection|keep-alive|transfer-encoding|upgrade)$/i;

/**
 * 非目标路径透传给真实的千问服务器。请求从原始 socket 流式转发；如果调用方
 * 已经为了判定脚本路由而读取了请求体，则用 options.body 重新写出去。
 * @param {import('node:http').IncomingMessage} req
 * @param {import('node:http').ServerResponse} res
 * @param {{hostname?:string,body?:Buffer,timeoutMs?:number,logger?:Console}} [options]
 */
export async function forwardToUpstream(req, res, { hostname, body, timeoutMs = 180_000, logger = console } = {}) {
	const host = hostname ?? hostnameOf(req.headers.host);
	let addresses;
	try {
		addresses = await resolveUpstream(host);
	} catch (error) {
		logger.warn?.(`[pass] ${host} DNS 失败：${error.message}`);
		return sendText(res, 502, "上游地址解析失败");
	}

	const headers = {};
	for (const [name, value] of Object.entries(req.headers)) {
		if (value === undefined || HOP_BY_HOP.test(name)) continue;
		headers[name] = Array.isArray(value) ? value.join(", ") : value;
	}
	headers.host = host;
	if (body !== undefined) headers["content-length"] = String(body.length);

	await new Promise(resolve => {
		let settled = false;
		const finish = (status, message) => {
			if (settled) return;
			settled = true;
			if (message) logger.warn?.(`[pass] ${host}：${message}`);
			sendText(res, status, message ?? "");
			resolve();
		};

		const upstreamReq = https.request(
			{
				hostname: host,
				port: 443,
				method: req.method,
				path: req.url,
				headers,
				servername: host,
				lookup: createUpstreamLookup(addresses),
				agent: false,
				timeout: timeoutMs,
			},
			upstreamRes => {
				if (settled) {
					upstreamRes.resume();
					return;
				}
				settled = true;
				const outHeaders = { ...upstreamRes.headers };
				for (const name of Object.keys(outHeaders)) if (HOP_BY_HOP.test(name)) delete outHeaders[name];
				// 上游有可能把重复的 Set-Cookie 塞进一个数组；Node 的 writeHead 能接受。
				res.writeHead(upstreamRes.statusCode ?? 502, outHeaders);
				upstreamRes.pipe(res);
				upstreamRes.on("error", () => res.destroy());
				resolve();
			},
		);

		upstreamReq.on("timeout", () => upstreamReq.destroy(new Error("上游请求超时")));
		upstreamReq.on("error", error => finish(502, `上游连接失败：${error.message}`));
		req.on("aborted", () => upstreamReq.destroy());

		if (body !== undefined) {
			upstreamReq.end(body);
		} else {
			req.pipe(upstreamReq);
		}
	});
}

/**
 * 启动本地 HTTPS 接管服务。hosts 改造后，这三个千问主机在这台电脑上都会解析到
 * 127.0.0.1，访问这里。
 * @param {{
 *   host?:string,port?:number,cert:string,key:string,
 *   storeDir:string,bundleDir:string,argument?:string,logger?:Console,
 *   forwardRequest?:Function, timeoutMs?:number
 * }} options
 */
export async function startBridge({
	host = "127.0.0.1",
	port = 443,
	cert,
	key,
	storeDir,
	bundleDir,
	argument = DEFAULT_ARGUMENT,
	logger = console,
	forwardRequest = forwardToUpstream,
	timeoutMs,
}) {
	const bundleHost = new BundleHost({ storeDir, bundleDir, logger, ...(timeoutMs ? { timeoutMs } : {}) });

	const handler = async (req, res) => {
		let hostname = "";
		let pathname = "";
		let bodyBuffer;
		try {
			hostname = hostnameOf(req.headers.host);
			if (!MANAGED_HOSTNAMES.includes(hostname)) return sendText(res, 421, "未知主机");
			try {
				pathname = new URL(req.url ?? "/", `https://${hostname}`).pathname;
			} catch {
				pathname = "/";
			}
			const route = classifyRequest(hostname, req.url ?? "/");
			if (!route) {
				logger.info?.(`[pass] ${hostname}${pathname}`);
				return await forwardRequest(req, res, { hostname, logger });
			}

			bodyBuffer = await readBody(req);
			const request = {
				url: `https://${hostname}${req.url}`,
				method: req.method ?? "GET",
				headers: flattenHeaders(req.headers),
				body: bodyBuffer.toString("utf8"),
			};
			const payload = await bundleHost.invoke(route.bundle, {
				request,
				argument,
				timeoutMs: BUNDLE_TIMEOUTS[route.bundle],
			});

			if (payload?.response) {
				logger.info?.(`[local] ${route.kind} ${hostname}${pathname} -> ${payload.response.status ?? 200}`);
				return sendResponse(res, payload.response);
			}
			// {} 是上游脚本的"原样放行"。已经读过请求体了，要把它交回去。
			logger.info?.(`[pass] ${route.kind} ${hostname}${pathname}（脚本放行）`);
			return await forwardRequest(req, res, { hostname, body: bodyBuffer, logger });
		} catch (error) {
			if (error instanceof PayloadTooLargeError) return sendText(res, 413, "请求体太大");
			logger.error?.(`[bridge] ${hostname}${pathname || "/"} 出错：${error?.stack ?? error}`);
			if (!res.headersSent) return sendText(res, 502, "SiriAIUltra 本地网关内部错误");
			res.destroy();
		}
	};

	const server = https.createServer({ key: fs.readFileSync(key), cert: fs.readFileSync(cert) }, (req, res) => {
		void handler(req, res);
	});
	// 有的客户端会先发 Expect: 100-continue 再等服务器同意；不处理会让请求卡住。
	server.on("checkContinue", (req, res) => {
		res.writeContinue();
		void handler(req, res);
	});
	server.keepAliveTimeout = 65_000;
	server.headersTimeout = 70_000;
	server.requestTimeout = 130_000;

	await new Promise((resolve, reject) => {
		server.once("error", reject);
		server.listen(port, host, () => {
			server.off("error", reject);
			resolve();
		});
	});
	const address = server.address();
	const actualPort = typeof address === "object" && address ? address.port : port;
	logger.info?.(`[bridge] 监听 https://${host}:${actualPort}，接管 ${MANAGED_HOSTNAMES.join(", ")}`);

	return {
		server,
		bundleHost,
		port: actualPort,
		host,
		async close() {
			await new Promise(resolve => server.close(resolve));
		},
	};
}
