import fs from "node:fs";
import path from "node:path";
import { DAEMON_LABEL } from "./constants.mjs";

/** @param {unknown} value */
const xml = value =>
	String(value)
		.replaceAll("&", "&amp;")
		.replaceAll("<", "&lt;")
		.replaceAll(">", "&gt;")
		.replaceAll('"', "&quot;");

/**
 * @param {{nodePath:string,cliPath:string,appDir:string,stdoutPath:string,stderrPath:string,environment?:Record<string,string>,version?:string}} options
 */
export function renderLaunchDaemonPlist({ nodePath, cliPath, appDir, stdoutPath, stderrPath, environment = {} }) {
	const env = Object.entries(environment)
		.map(([key, value]) => `\t\t<key>${xml(key)}</key>\n\t\t<string>${xml(value)}</string>`)
		.join("\n");
	return `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>${xml(DAEMON_LABEL)}</string>
	<key>ProgramArguments</key>
	<array>
		<string>${xml(nodePath)}</string>
		<string>${xml(cliPath)}</string>
		<string>daemon</string>
	</array>
	<key>WorkingDirectory</key>
	<string>${xml(appDir)}</string>
	<key>RunAtLoad</key>
	<true/>
	<key>KeepAlive</key>
	<true/>
	<key>ThrottleInterval</key>
	<integer>10</integer>
	<key>ProcessType</key>
	<string>Standard</string>
	<key>StandardOutPath</key>
	<string>${xml(stdoutPath)}</string>
	<key>StandardErrorPath</key>
	<string>${xml(stderrPath)}</string>
${env ? `\t<key>EnvironmentVariables</key>\n\t<dict>\n${env}\n\t</dict>\n` : ""}</dict>
</plist>
`;
}

/**
 * @param {ReturnType<import('./paths.mjs').makeLayout>} layout
 * @param {{version?:string}} [options]
 */
export function writeLaunchDaemonPlist(layout, { version = "" } = {}) {
	fs.mkdirSync(layout.launchdDir, { recursive: true, mode: 0o755 });
	fs.mkdirSync(path.dirname(layout.daemonLog), { recursive: true, mode: 0o755 });
	const cliPath = path.join(layout.appDir, "bin", "siriaiultra.mjs");
	const nodePath = fs.realpathSync(process.execPath);
	const plist = renderLaunchDaemonPlist({
		nodePath,
		cliPath,
		appDir: layout.appDir,
		stdoutPath: layout.daemonLog,
		stderrPath: layout.daemonErrLog,
		environment: { SIRIAIULTRA_DAEMON: "1", ...(version ? { SIRIAIULTRA_VERSION: version } : {}) },
	});
	const temp = `${layout.launchdPlist}.tmp`;
	fs.writeFileSync(temp, plist, { mode: 0o644 });
	fs.renameSync(temp, layout.launchdPlist);
	fs.chmodSync(layout.launchdPlist, 0o644);
	return layout.launchdPlist;
}
