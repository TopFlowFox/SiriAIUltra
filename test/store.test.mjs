import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { test } from "node:test";
import { KeyValueStore } from "../src/store.mjs";

test("KeyValueStore：按 Surge 的 write(value,key) 语义持久化，null 删除", () => {
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), "siriaiultra-store-"));
	try {
		const store = new KeyValueStore(dir);
		assert.equal(store.read("missing"), null);
		assert.equal(store.write('{"a":1}', "SiriLLM"), true);
		assert.equal(store.read("SiriLLM"), '{"a":1}');
		assert.deepEqual(store.readJson("SiriLLM", null), { a: 1 });
		const keys = fs.readdirSync(dir);
		assert.equal(keys.length, 1);
		assert.ok(keys[0].endsWith(".dat"));
		assert.equal(store.write(null, "SiriLLM"), true);
		assert.equal(store.read("SiriLLM"), null);
		assert.equal(store.write(JSON.stringify({ key: "sk-test" }), "SiriLLMSettings"), true);
		assert.match(store.read("SiriLLMSettings"), /sk-test/);
	} finally {
		fs.rmSync(dir, { recursive: true, force: true });
	}
});
