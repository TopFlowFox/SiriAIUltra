import fs from "node:fs";
import path from "node:path";

/**
 * Surge `$persistentStore` 的磁盘替身：一个键一个文件，值保持字符串原样。
 * siri-llm 自己负责 JSON.stringify / JSON.parse，所以这里不要偷偷改格式。
 */
export class KeyValueStore {
	/** @param {string} dir 存储目录 */
	constructor(dir) {
		this.dir = dir;
	}

	/** @param {string} key */
	fileOf(key) {
		return path.join(this.dir, `${encodeURIComponent(String(key))}.dat`);
	}

	/**
	 * @param {string} key
	 * @returns {string|null}
	 */
	read(key) {
		try {
			return fs.readFileSync(this.fileOf(key), "utf8");
		} catch (error) {
			if (error.code === "ENOENT") return null;
			throw error;
		}
	}

	/**
	 * @param {string} key
	 * @param {string|object} value
	 */
	writeJson(key, value) {
		this.write(JSON.stringify(value), key);
	}

	/**
	 * @param {string} key
	 * @param {*} fallback
	 */
	readJson(key, fallback) {
		const text = this.read(key);
		if (text === null) return fallback;
		try {
			return JSON.parse(text);
		} catch {
			return fallback;
		}
	}

	/**
	 * Surge 的参数顺序是 write(value, key)，传 null 表示删除。
	 * @param {string|null|undefined} value
	 * @param {string} key
	 * @returns {boolean}
	 */
	write(value, key) {
		if (value === null || value === undefined) return this.remove(key);
		try {
			fs.mkdirSync(this.dir, { recursive: true, mode: 0o700 });
			const target = this.fileOf(key);
			const temp = `${target}.${process.pid}.tmp`;
			fs.writeFileSync(temp, String(value), { mode: 0o600 });
			fs.renameSync(temp, target);
			return true;
		} catch {
			return false;
		}
	}

	/**
	 * @param {string} key
	 * @returns {boolean}
	 */
	remove(key) {
		try {
			fs.unlinkSync(this.fileOf(key));
			return true;
		} catch (error) {
			return error.code === "ENOENT";
		}
	}
}
