import assert from "node:assert/strict";
import { test } from "node:test";
import { applyManagedBlock, findHostsConflicts, hasManagedBlock, removeManagedBlock } from "../src/hosts.mjs";

const ORIGINAL = "##\n# Host Database\n127.0.0.1 localhost\n255.255.255.255 broadcasthost\n";

test("hosts 托管块：写入三个千问主机、幂等、可移除、保留用户原内容", () => {
	const installed = applyManagedBlock(ORIGINAL);
	assert.ok(hasManagedBlock(installed));
	for (const host of ["prod-yabuli.qianwen.com", "oauth2-open.qianwen.com", "yabuli-sh-prod.oss-cn-shanghai.aliyuncs.com"]) {
		assert.match(installed, new RegExp(`^127\\.0\\.0\\.1 ${host.replaceAll(".", "\\.")}$`, "m"));
	}
	assert.ok(installed.includes("127.0.0.1 localhost"));
	assert.equal(applyManagedBlock(installed), installed, "重复安装应幂等");
	const restored = removeManagedBlock(installed);
	assert.ok(!hasManagedBlock(restored));
	assert.ok(restored.includes("127.0.0.1 localhost"));
	assert.ok(!restored.includes("prod-yabuli.qianwen.com"));
});

test("hosts 冲突检测：既有的非回环映射会被发现，托管块本身不算冲突", () => {
	assert.deepEqual(findHostsConflicts("10.0.0.5 prod-yabuli.qianwen.com\n"), ["10.0.0.5 prod-yabuli.qianwen.com"]);
	const safe = applyManagedBlock("1.2.3.4 example.com\n");
	assert.deepEqual(findHostsConflicts(safe), []);
	assert.deepEqual(findHostsConflicts("127.0.0.1 prod-yabuli.qianwen.com\n"), []);
});
