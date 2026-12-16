import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { test } from "node:test";
import { ensureCertificates, inspectCertificates } from "../src/certs.mjs";
import { MANAGED_HOSTNAMES } from "../src/constants.mjs";

test("本地 CA / 服务器证书：SAN 覆盖三个主机、私钥 600、可复用", () => {
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), "siriaiultra-certs-test-"));
	try {
		const certs = ensureCertificates(dir);
		assert.equal(certs.created, true);
		assert.match(certs.caSha1, /^[0-9a-f]{40}$/);
		const text = execFileSync("/usr/bin/openssl", ["x509", "-in", certs.serverCert, "-noout", "-text"], { encoding: "utf8" });
		for (const host of MANAGED_HOSTNAMES) assert.ok(text.includes(`DNS:${host}`), `证书缺少 ${host}`);
		assert.equal(fs.statSync(certs.serverKey).mode & 0o777, 0o600);
		assert.equal(fs.statSync(certs.caKey).mode & 0o777, 0o600);
		const second = ensureCertificates(dir);
		assert.equal(second.created, false);
		assert.equal(second.caSha1, certs.caSha1);
		assert.equal(inspectCertificates(dir).usable, true);
	} finally {
		fs.rmSync(dir, { recursive: true, force: true });
	}
});
