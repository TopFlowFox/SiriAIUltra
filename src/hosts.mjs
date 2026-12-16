import { MANAGED_HOSTNAMES } from "./constants.mjs";

export const HOSTS_BLOCK_START = "# >>> SiriAIUltra managed block >>>";
export const HOSTS_BLOCK_END = "# <<< SiriAIUltra managed block <<<";

/**
 * 生成托管块。只使用 127.0.0.1；自写服务也只监听回环地址。
 * @param {string[]} hostnames
 */
export function renderManagedBlock(hostnames = MANAGED_HOSTNAMES) {
	return [HOSTS_BLOCK_START, ...hostnames.map(host => `127.0.0.1 ${host}`), HOSTS_BLOCK_END].join("\n");
}

/** @param {string} text */
export function hasManagedBlock(text) {
	return text.split(/\r?\n/).some(line => line.trim() === HOSTS_BLOCK_START);
}

/**
 * 去掉托管块；保留用户自己的其他行。
 * @param {string} text
 * @returns {string}
 */
export function removeManagedBlock(text) {
	const lines = text.split(/\r?\n/);
	const start = lines.findIndex(line => line.trim() === HOSTS_BLOCK_START);
	if (start < 0) return text;
	const end = lines.findIndex((line, index) => index > start && line.trim() === HOSTS_BLOCK_END);
	if (end < 0) throw new Error("hosts 里的 SiriAIUltra 托管块不完整，请先检查 /etc/hosts");
	lines.splice(start, end - start + 1);
	while (lines.length > 0 && lines[lines.length - 1] === "") lines.pop();
	return `${lines.join("\n")}\n`;
}

/**
 * 写入托管块。重复调用是幂等的（先去掉旧块再写）。
 * 原文件最后一行的内容和所有非托管行都不动。
 * @param {string} text
 * @param {string[]} [hostnames]
 * @returns {string}
 */
export function applyManagedBlock(text, hostnames = MANAGED_HOSTNAMES) {
	const without = removeManagedBlock(text);
	const base = without.replace(/\n+$/, "");
	const block = renderManagedBlock(hostnames);
	return `${base ? `${base}\n\n` : ""}${block}\n`;
}

/**
 * 列出用户原本写在 hosts 里、可能与托管主机冲突的非 127.0.0.1 映射。
 * @param {string} text
 * @param {string[]} [hostnames]
 * @returns {string[]}
 */
export function findHostsConflicts(text, hostnames = MANAGED_HOSTNAMES) {
	const wanted = new Set(hostnames);
	const without = removeManagedBlock(text);
	const hits = new Set();
	for (const raw of without.split(/\r?\n/)) {
		const line = raw.replace(/#.*$/, "").trim();
		if (!line) continue;
		const fields = line.split(/\s+/);
		if (fields[0] === "127.0.0.1" || fields[0] === "::1") continue;
		for (const name of fields.slice(1)) {
			const host = name.toLowerCase();
			if (wanted.has(host)) hits.add(line);
		}
	}
	return [...hits];
}
