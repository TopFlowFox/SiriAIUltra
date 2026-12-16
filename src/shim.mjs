import { AsyncLocalStorage } from "node:async_hooks";
import fs from "node:fs";
import path from "node:path";
import vm from "node:vm";
import { KeyValueStore } from "./store.mjs";

const HTTP_METHODS = ["get", "post", "put", "delete", "head", "options", "patch"];
const DEFAULT_WAIT_MS = 130_000;

const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));

/**
 * 在一个 Node 进程里给上游的 Surge 脚本提供最小宿主 API。
 *
 * 我们直接执行第三方源码里已经构建好的 dist/SiriLLM.*.js；这些文件把 util
 * 一起打包了，只依赖 Surge 的全局变量。这里用 AsyncLocalStorage 让每个
 * 请求的 $request / $argument / $done 不互相串线，$persistentStore 则落到
 * 本地磁盘。这样不需要 @nsnanocat/util 运行依赖，也不用改上游代码。
 */
export class BundleHost {
	/**
	 * @param {{storeDir:string,bundleDir:string,logger?:Console,timeoutMs?:number}} options
	 */
	constructor({ storeDir, bundleDir, logger = console, timeoutMs = DEFAULT_WAIT_MS }) {
		this.store = new KeyValueStore(storeDir);
		this.bundleDir = bundleDir;
		this.logger = logger;
		this.timeoutMs = timeoutMs;
		this.als = new AsyncLocalStorage();
		this.scripts = new Map();
		this.installGlobals();
	}

	installGlobals() {
		const host = this;
		const defineGetter = (name, getter) => {
			Object.defineProperty(globalThis, name, { configurable: true, enumerable: true, get: getter });
		};

		defineGetter("$request", () => host.als.getStore()?.request);
		defineGetter("$argument", () => host.als.getStore()?.argument);
		defineGetter("$environment", () => ({ "surge-version": "5.5.0", "surge-build": "local", system: "macOS", language: "zh-Hans" }));
		defineGetter("$script", () => {
			const context = host.als.getStore();
			return { name: context?.scriptName ?? "SiriLLM", type: "http-request", startTime: context?.startedAt ?? Date.now() / 1000, sessionID: "local", binaryBodyMode: false };
		});

		globalThis.$done = payload => {
			const context = host.als.getStore();
			if (context?.finish) context.finish(payload);
		};

		globalThis.$persistentStore = {
			read: key => {
				try {
					return host.store.read(key);
				} catch (error) {
					host.logger.warn?.(`[store] 读取 ${key} 失败：${error.message}`);
					return null;
				}
			},
			write: (value, key) => host.store.write(value, key),
		};

		globalThis.$notification = {
			post: (...parts) => host.logger.info?.(`[notification] ${parts.filter(Boolean).join(" | ")}`),
		};

		globalThis.$httpClient = {};
		for (const method of HTTP_METHODS) {
			globalThis.$httpClient[method] = (options, callback) => {
				host.httpRequest(method, options).then(
					result => callback(null, result.response, result.body),
					error => callback(error?.message ?? String(error)),
				);
			};
		}
	}

	/**
	 * @param {string} method
	 * @param {string|object} rawOptions
	 * @returns {Promise<{response:{status:number,headers:Record<string,string>},body:string|Uint8Array}>}
	 */
	async httpRequest(method, rawOptions) {
		const options = typeof rawOptions === "string" ? { url: rawOptions } : { ...rawOptions };
		if (!options.url) throw new Error("$httpClient 缺少 URL");
		const seconds = Number.parseFloat(options.timeout ?? 5);
		if (!Number.isFinite(seconds) || seconds <= 0) throw new Error("$httpClient 的 timeout 不合法");

		const headers = {};
		for (const [name, value] of Object.entries(options.headers ?? {})) headers[name] = String(value);
		let body;
		if (options.body !== undefined && options.body !== null) {
			if (typeof options.body === "string" || options.body instanceof Uint8Array || options.body instanceof ArrayBuffer) body = options.body;
			else {
				body = JSON.stringify(options.body);
				if (!Object.keys(headers).some(name => name.toLowerCase() === "content-type")) headers["Content-Type"] = "application/json";
			}
		}

		let response;
		try {
			response = await fetch(options.url, {
				method: method.toUpperCase(),
				headers,
				...(body !== undefined && method !== "get" && method !== "head" ? { body } : {}),
				redirect: options.redirection === false ? "manual" : "follow",
				signal: AbortSignal.timeout(Math.max(1, Math.round(seconds * 1000))),
			});
		} catch (error) {
			if (error?.name === "TimeoutError") throw new Error(`请求超时（${seconds} 秒）`);
			const cause = error?.cause?.message ? `：${error.cause.message}` : "";
			throw new Error(`${error?.message ?? error}${cause}`);
		}

		const responseHeaders = Object.fromEntries(response.headers.entries());
		const binary = options["binary-mode"] === true || options.binaryMode === true;
		const data = binary ? new Uint8Array(await response.arrayBuffer()) : await response.text();
		return { response: { status: response.status, headers: responseHeaders }, body: data };
	}

	/** @param {string} scriptName */
	script(scriptName) {
		let script = this.scripts.get(scriptName);
		if (!script) {
			const file = path.join(this.bundleDir, scriptName);
			script = new vm.Script(fs.readFileSync(file, "utf8"), { filename: file });
			this.scripts.set(scriptName, script);
		}
		return script;
	}

	/**
	 * 执行上游构建产物，等到它调用 $done。
	 * @param {string} scriptName 例如 SiriLLM.request.js
	 * @param {{request:{url:string,method?:string,headers?:Record<string,string>,body?:string},argument:string,timeoutMs?:number}} input
	 * @returns {Promise<object>} 上游传给 $done 的对象；放行时通常是 {}
	 */
	invoke(scriptName, { request, argument, timeoutMs }) {
		const script = this.script(scriptName);
		const waitMs = timeoutMs ?? this.timeoutMs;
		return new Promise((resolve, reject) => {
			let settled = false;
			const timer = setTimeout(() => {
				if (settled) return;
				settled = true;
				reject(new Error(`${scriptName} 在 ${Math.round(waitMs / 1000)} 秒内没有调用 $done`));
			}, waitMs);
			timer.unref?.();

			const context = {
				request: { method: request.method ?? "GET", ...request },
				argument,
				startedAt: Date.now() / 1000,
				scriptName,
				finish: payload => {
					if (settled) return;
					settled = true;
					clearTimeout(timer);
					resolve(payload ?? {});
				},
			};

			this.als.run(context, () => {
				try {
					script.runInThisContext();
				} catch (error) {
					// 脚本在调用 run() 前就抛出时，上游自己的 catch 还没有接管。
					// 先让同步的 Promise 回调跑一下，再决定是否 reject，避免吞掉它自己的兜底。
					queueMicrotask(() => {
						if (settled) return;
						settled = true;
						clearTimeout(timer);
						reject(error);
					});
				}
			});
		});
	}
}

export { sleep };
