import Foundation

enum Const {
	static let productName = "SiriAIUltra"
	static let version = GeneratedVersion.value
	static let siriHost = "prod-yabuli.qianwen.com"
	static let oauthHost = "oauth2-open.qianwen.com"
	static let imageHost = "yabuli-sh-prod.oss-cn-shanghai.aliyuncs.com"
	static let managedHosts = [siriHost, oauthHost, imageHost]
	static let daemonLabel = "com.neartop.siriaiultra"
	static let hostsStart = "# >>> SiriAIUltra managed block >>>"
	static let hostsEnd = "# <<< SiriAIUltra managed block <<<"
	static let cliMarker = "SiriAIUltra CLI launcher"
	static let caCommonName = "SiriAIUltra Local CA"
	static let panelURL = "https://oauth2-open.qianwen.com/gateway/oauth/banned"
	static let accountPath = "/gateway/oauth2/me"
	static let entryPath = "/gateway/oauth/banned"
	static let panelPath = "/siri-llm/"
	static let bundleNames = [
		"SiriAIUltra.request.js",
		"SiriAIUltra.account.js",
		"SiriAIUltra.web.js",
		"SiriAIUltra.image.js",
	]
}

struct Layout {
	let root: String
	let appDir: String
	let binaryPath: String
	let resourcesDir: String
	let varDir: String
	let storeDir: String
	let certDir: String
	let logDir: String
	let manifestPath: String
	let originalHostsPath: String
	let launchdDir: String
	let launchdPlist: String
	let cliLink: String
	let daemonLog: String
	let daemonErrLog: String

	init(root: String = "/Library/Application Support/SiriAIUltra",
		 hostsFile: String = "/etc/hosts",
		 launchdDir: String = "/Library/LaunchDaemons",
		 cliLink: String = "/usr/local/bin/siriaiultra") {
		self.root = root
		self.appDir = root + "/app"
		self.binaryPath = root + "/app/SiriAIUltraNative"
		self.resourcesDir = root + "/app/resources"
		self.varDir = root + "/var"
		self.storeDir = root + "/var/store"
		self.certDir = root + "/var/certs"
		self.logDir = root + "/var/logs"
		self.manifestPath = root + "/install.json"
		self.originalHostsPath = root + "/var/hosts.original"
		self.launchdDir = launchdDir
		self.launchdPlist = launchdDir + "/" + Const.daemonLabel + ".plist"
		self.cliLink = cliLink
		self.daemonLog = root + "/var/logs/daemon.log"
		self.daemonErrLog = root + "/var/logs/daemon.err.log"
		self.hostsFile = hostsFile
	}

	let hostsFile: String
}

let defaultLayout = Layout()
