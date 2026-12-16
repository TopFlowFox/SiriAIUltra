import assert from "node:assert/strict";
import { test } from "node:test";
import { renderLaunchDaemonPlist } from "../src/launchd.mjs";

test("LaunchDaemon plist 转义 XML 并带上关键字段", () => {
	const text = renderLaunchDaemonPlist({
		nodePath: "/usr/local/bin/node",
		cliPath: "/Library/Application Support/SiriAIUltra/app/bin/siriaiultra.mjs",
		appDir: "/Library/Application Support/SiriAIUltra/app",
		stdoutPath: "/tmp/a & b.log",
		stderrPath: "/tmp/err.log",
		environment: { SIRIAIULTRA_DAEMON: "1" },
	});
	assert.match(text, /<string>com\.neartop\.siriaiultra<\/string>/);
	assert.match(text, /<key>KeepAlive<\/key>\s*<true\/>/);
	assert.match(text, /&amp; b\.log/);
	assert.match(text, /<string>daemon<\/string>/);
});
