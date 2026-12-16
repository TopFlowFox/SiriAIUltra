# SiriAIUltra 原生 Swift 版设计

这是原生 Swift 实现的设计说明。

## 分层

| 层 | 语言 / 框架 | 职责 |
| --- | --- | --- |
| CLI / 安装器 | Swift + Foundation | `install`、`restore`、`status`、`logs`、`open`、`daemon`；hosts、证书、信任、LaunchDaemon、设置文件、一键还原 |
| HTTPS 服务 | Swift + Network.framework | `NWListener` 绑定 `127.0.0.1:443`，NWProtocolTLS 提供本地证书，手写 HTTP/1.1 解析与响应编码 |
| 协议逻辑 | 上游 siri-llm 1.6.2 `dist/*.js`，运行在系统 JavaScriptCore | 解析千问请求、构造模型调用、SSE 事件、写作/视觉/画图、账号、设置面板后端 |
| 宿主桥 | Swift | 为 JSCore 注入 Surge 全局 API（`$request`、`$argument`、`$done`、`$persistentStore`、`$httpClient`、`$notification`、`$environment`、`$script`） |
| 存储 | Swift + 文件 | 与 siri-llm 同步写兼容的“一键一文件”字符串键值库，供设置/会话/图片/统计使用 |
| 透传 | Swift + `NWConnection` + 系统 `dig` | 未命中的主机路径绕过 `/etc/hosts` 直接连真实千问服务器；使用公共 DNS 解析 |

没有 Node 进程，没有 npm/CocoaPods 依赖。Xcode 工程只链接系统
`Network.framework`、`Security.framework`、`JavaScriptCore.framework`。

## 请求流

1. `/etc/hosts` 将 `prod-yabuli.qianwen.com`、`oauth2-open.qianwen.com`、
   `yabuli-sh-prod.oss-cn-shanghai.aliyuncs.com` 指向 `127.0.0.1`。
2. `SiriAIUltraNative daemon`（LaunchDaemon，root）用 `NWListener` 监听
   `127.0.0.1:443`，TLS identity 从 `var/certs/identity.p12` 经
   `SecPKCS12Import` + `kSecImportToMemoryOnly` 导入。
3. 每条 `NWConnection` 有独立的串行队列和 `ClientConnection`，解析 HTTP/1.1
   请求后按主机 + 路径分类：
   - `/v1/sessions/(可选会话)/responses` → `SiriAIUltra.request.js`
   - `/gateway/oauth2/me` → `SiriAIUltra.account.js`
   - `/gateway/oauth/banned` / `/siri-llm/**` → `SiriAIUltra.web.js`
   - 本地图片路径 → Swift 从 `SiriAIUltraImage_<id>` 读取分块并 base64 解码
   - 其他路径 → `UpstreamForwarder` 透传
4. 每次 JSCore 调用使用独立 `JSContext`，运行在同一个串行队列上。`$done(payload)`
   的 block 把 payload 转为 Swift `JSHTTPResponse`；`{}` 表示放行透传。
5. 响应用 `Content-Length` + `Connection: close` 返回。对于 Siri SSE 内容，
   上游 JS 生成完整字符串后一次写回（和 siri-llm 的非流式行为一致）。

## JavaScriptCore 宿主

`JSBridge.swift` 在 `JSContext` 里执行一段 bootstrap JS，提供：

- `console.*` → Swift 日志
- `setTimeout` / `clearTimeout` → Swift 定时器转回 JS
- `$persistentStore.read/write` → `KeyValueStore`
- `$httpClient.get/post/...` → Swift `URLSession` 请求；options 用
  `JSON.stringify` 传入 Swift，response 的 status/headers/body 回填
- `$notification.post` → 日志
- `$done` → 结束当前 JS 会话

图片下载需要 `binary-mode` 响应体是真正的 `Uint8Array`。macOS JSCore 的
`JSObjectMakeTypedArray` 在这个 Swift 宿主里创建出的对象
`ArrayBuffer.isView` 为 false；因此改用 JS 侧 base64 解码函数
`__siriB64ToBytes` 构造 `new Uint8Array(...)`。

并发：一次 HTTP 请求对应一个 JSContext；`JSContextBridge` 用串行队列保护
所有 JSCore 访问。JS 的 `$httpClient` 回调完成时 dispatch 回该队列，再通过
保存的 JS 回调函数继续执行 Promise 链。

请求体与响应体的转换全部在 Swift 中完成，不经过 Node。`$argument` 是写死的
siri-llm 1.6.2 默认参数 JSON；用户设置保存在 `SiriAIUltraSettings` 键中并由上游
`loadArgs()` 合并，与上游参数/设置面板模型一致。

## 系统集成

安装路径：

- root: `/Library/Application Support/SiriAIUltra`
- app: `<root>/app/SiriAIUltraNative` + `<root>/app/resources/`
- state: `<root>/var/store/`
- 设置保留: `/Library/Application Support/SiriAIUltra.settings/SiriAIUltraSettings.dat`
- certs: `<root>/var/certs/` (`ca.pem`, `ca.key`, `server.pem`, `server.key`, `identity.p12`)
- hosts 原文: `<root>/var/hosts.original`
- plist: `/Library/LaunchDaemons/com.neartop.siriaiultra.plist`
- CLI 启动器: `/usr/local/bin/siriaiultra`（sh 脚本）
- 日志: `<root>/var/logs/daemon.log` / `daemon.err.log`

`install` 用 `/usr/bin/openssl` 生成 CA 和 SAN 覆盖三个主机的服务器证书（825 天），
用 `/usr/bin/security add-trusted-cert ... -p ssl` 加入 admin 信任，并由
`security verify-cert` 校验。重装会复用仍有效且已被系统信任的证书，否则重新生成
并先清掉旧的 CA 信任。`identity.p12` 用固定本地口令保护，文件 600，位于 root-only 目录。

`install` 成功并已在 443 端口提供对外的 TLS 服务后，CLI（`Main.swift` 的
`openControlPanelAfterInstall`）会用默认浏览器打开一次控制面板
`https://oauth2-open.qianwen.com/gateway/oauth/banned`。daemon 是 root 运行，直接
`open` 不一定落在当前桌面，因此先读 `/dev/console` 的当前用户，通过
`launchctl asuser <uid> /usr/bin/open <url>` 打开；拿不到 uid 时退回直接 `open`。
`install --no-open` 可跳过这次自动打开。

`restore` 依次停服务、删 plist、恢复 hosts、删信任/证书、删 CLI，再按面板的
保留开关决定是否把 `SiriAIUltraSettings` 复制到独立的 settings vault，然后删整个
root，并结束 mDNSResponder 刷新 DNS。它可重复执行并容忍文件已不存在。

## 卸载后保留密钥（面板可开关）

用户要求：卸载 / 重装不能丢掉面板里保存的模型与 API Key。`SiriAIUltraSettings`
是上游的唯一设置键，所以只保留它，不保留会话、图片、面板 token、证书等。

- 设置面板「设置」页新增卡片「卸载后保留设置与密钥」，默认开启。卡片是
  `HTTPService.injectRetentionToggle` 在上游面板 HTML 末尾注入的一段带 CSP nonce
  的 `<script>`，通过 MutationObserver 在进入设置页时追加 DOM，不修改上游
  `SiriAIUltra.web.js` 构建产物。开关状态放在
  `/Library/Application Support/SiriAIUltra.settings/KeepSettingsOnUninstall.dat`
  （`"1"`/`"0"`，独立于 `SiriAIUltraSettings.dat`）。
- 卸载时（`restore`，不带 `--purge-settings` 且开关为开）如果 store 里有
  `SiriAIUltraSettings`，用同一个 `KeyValueStore` 格式写到
  `/Library/Application Support/SiriAIUltra.settings/SiriAIUltraSettings.dat`；
  这个目录在 root 应用目录之外，独立 700/600 权限。
- 开关关闭时 `restore` 不写这份 `SiriAIUltraSettings.dat`，并在日志里说明
  “控制面板的“卸载后保留密钥”已关闭：卸载时不保留模型设置和密钥”。开关本身
  保留，所以重装后仍是关闭状态，直到用户在面板里重新打开。
- 重新安装时 `restoreSettingsFromVault` 只在 store 没有设置时读回 vault 的 JSON
  对象，写回 `store/SiriAIUltraSettings.dat`，成功后只删 `SiriAIUltraSettings.dat`，保留
  `KeepSettingsOnUninstall.dat`。随后才应用 CLI `--set` / `--provider` 等参数；
  普通“覆盖安装 / 更新”store 本来就在，不碰 vault。
- 失败安装的回滚也走 `restore`，不会把现有 vault 覆盖成空文件（只有当前 store
  有设置才写 vault）。
- 菜单 `4` / `restore --purge-settings` 会删除 vault，作为真正的彻底卸载。

因为 `SiriAIUltraSettings.dat` 是明文 JSON，仍放在 root-only 路径里；API Key 的
保护边界和安装态一致。install 成功后只移走 `SiriAIUltraSettings.dat`，所以不会留下
旧设置副本；“已清空设置后又被旧 vault 复活”的问题不会发生。关闭开关时
`setKeepSettingsOnUninstall` 会立刻删掉旧 `SiriAIUltraSettings.dat`。

### 面板开关接口

`POST /siri-llm/api/siriaiultra-retention` 由 Swift 在进入 JS 之前直接处理，
与上游面板 API 一样检查 `Sec-Fetch-Site: same-origin` 和 `X-Siri-Token`（对比
`SiriAIUltraPanelToken` 里的令牌与 t 时间戳，2 小时有效）。body 为空/`{}` 读状态，
`{"keep":true|false}` 写状态；响应只有 `{"ok":true,"keep":true|false}`，从不返回
任何 API Key 或设置值。前端脚本只用这个接口切开关，不读上游设置内容。

本地性：vault 的读写函数全部在 Swift 文件 IO；`preserveSettingsForReinstall`、
`restoreSettingsFromVault`、`setKeepSettingsOnUninstall` 只接收 `Layout` 路径，
不创建 `URLSession`/网络请求。vault 不参与 `$httpClient` 或任何远程同步。正常
模型调用仍会把 API Key 作为鉴权头发送给你配置的服务商（这是上游 siri-llm 的
必要行为），但“保留文件”本身不会上传。

## hosts 自愈

`HostsGuard` 在 daemon 里用一个 1 秒周期的 `DispatchSourceTimer` 读
`/etc/hosts`。`managedHostsBlockIsComplete` 会检查托管块是否恰好一份、起止
标记齐全，以及三行 `127.0.0.1 <host>` 是否都在。连续两次检查不完整后，用
`applyManagedHostsBlock` 在当前内容上重新拼接我们的块（其他 App 的条目保留），
原地写入并刷新 DNS。写入保留原文件的属主/权限；自己的写入不会再触发补写。

它只处理“块被覆盖/删掉/被改写”的情况，不能调和“另一个 App 也把这三个域名
映射到别处”的域名级冲突。`restore` 先 bootout 服务再动 hosts，不会抢回被
还原掉的块。

## 卸载与初始状态

- hosts 原文件备份在 `var/hosts.original`；正常情况下还原是逐字节恢复。
- 若用户后来修改过 hosts，则只移除带 `# >>> SiriAIUltra managed block >>>` 标记的块。
- 只删除带 `SiriAIUltra CLI launcher` 标记的启动器或指向 app 副本的软链接。
- 证书按 manifest 的 SHA-1 和 Common Name `SiriAIUltra Local CA` 删除。
- 系统信任修改在 macOS 上会弹认证窗口；原生命令在终端中运行时，系统会显示
  “正在对系统证书信任设置进行更改”的授权框，需要输入密码或触控 ID。这是 macOS
  安全模型的一部分，不是实现可以绕过的步骤。

## 透传

`UpstreamForwarder` 用系统自带的 `/usr/bin/dig` 直接询问公共 DNS（223.5.5.5、
223.6.6.6、119.29.29.29、8.8.8.8）拿真实 IPv4，不用系统 resolver（避免 `/etc/hosts`
把请求绕回本地）。然后用 `NWConnection` 建立到该 IP 的 TLS（SNI 设为真实主机名），
发送 HTTP/1.1 请求、读取响应、解析状态/头/体（包括 chunked 解码），再回给 Siri。
透传响应会重新计算 Content-Length。

## 侧边栏「聊天记录」页

上游的 `SiriAIUltraSessions` 存了追问用的最近对话（最多 6 段、每段 24 条、24k 字，
约 1 小时过期），但上游设置面板原本只把请求的元数据（时间、模型、耗时、字数）
放在「最近请求」里，没有正文。现在它是设置面板自己的第 6 个页面，不再用独立
HTML、MutationObserver 注入的侧栏按钮或 `/siri-llm/history` 路由。

改动都在 vendored 的 `第三方源码/siri-llm/src/`：

- `session.mjs` 新增 `listConversations()`：读 `SiriAIUltraSessions.dat` 的
  `{会话号: {t, messages:[{role, parts}]}}`，按 `t` 倒序取最多 6 段；title
  取第一条 user 消息的第一个 text part（空白折叠），没有文字时用 `[图片]` /
  `未命名会话`；输出只含 `{role,parts}`，text 原样、image 只输出 `{type:"image"}`，
  不把 base64 送给浏览器。时间格式走上游 `time("MM-dd HH:mm", t)`。
- `web-api.mjs` 的 `buildView()` 返回 `chatHistory: listConversations()`。它仍由
  原有带令牌的面板 state API 提供，不新增公开接口。
- `web-client.mjs` 的 `PAGES` 在「接管」与「设置」之间加入
  `{ id:"history", label:"聊天记录", glyph:"message", cards:["chatHistory"] }`；
  新增 `chatHistoryCard`，用和提示词页相同的 `card` / `card-head click` /
  `grow` / `hint` / `chev` / `icon("chevron")` 折叠结构。每个会话一张卡，
  **标题是用户首条发送内容**，hint 显示时间和发送/回复条数；第一段默认展开，
  其余点开后显示「发送」/「回复」正文。`renderPage` / `renderChrome` 的原有
  页面壳、侧栏高亮、标题栏（h1.page-title）、运行状态 pill 全部复用，所以不会
  跳转页面。
- `web-style.mjs` 只补了 `.history-cards`、`.history-messages`、
  `.history-message`、`... .who`、`.history-text`、`.history-note` 几个用现有 CSS
  变量的样式（`white-space:pre-wrap`、长词换行等），没有独立页面 CSS。
- 用上游依赖里的 esbuild 只重建 `dist/SiriAIUltra.web.js`（`esbuild.build({...bundleOptions,
  entryPoints:{ "SiriAIUltra.web":"src/web.entry.mjs" }})`）。测试里导航数量从 5 改为 6，
  `npm test` 627 项中 623 通过、0 失败、4 跳过。

注意：这不是永久聊天归档，而是现有的本地临时会话；若要长期记录，需要另加
归档和清理机制。

## DeepSeek Harness 桥接（`dsh-plugin/`）

桥接把「Siri 原生接入千问」和「DSH 的模型/agent」接起来，但不改 Siri 的 JS 协议：
`SiriAIUltra.request.js` 仍按原来的 OpenAI 兼容 Relay 调用并生成 Siri SSE，只是模型
不再去用户配置的服务商，而是去本机 DSH 插件的 `/api/siriaiultra/v1/chat/completions`。

### DSH 侧插件

- 包名为 `siriaiultra-dsh-bridge`，`inject = ['webServer', 'sessionController']`，
  `cordis.patch.yml` 插入一条 Host row。插件在 DSH 已有 webServer 上注册
  `kind:"prefix", path:"/api/siriaiultra", auth:"anonymous"`（匿名路由自身再用每次
  启动的随机 Bearer token 校验，所以无令牌拿不到；路由必须显式匿名，root
  daemon 没有 DSH 浏览器 cookie）。
- 启动时把 `{bridge, protocol:1, origin, baseUrl, v1Url, token, sessionId,
  workspace, pid,…}` 原子写入 `$DSH_HOME/siriaiultra-bridge.json`（默认
  `~/.dsh/`，0600）。`sessionId` 不变；token 首次随机，之后重用。
- `/status` 给 SiriAIUltra 的探测用，`/v1/models` 提供虚拟模型名，
  `/v1/chat/completions` 取 `messages` 里最后一条 `role:"user"` 的文本。Siri
  自己的 `SiriAIUltraSessions` 上下文和 system prompt 不送进 Harness，避免两边
  重复记忆；Harness 的 session log 是唯一上下文来源。
- 会话：第一次没有 sessionId 时用 `sessionController.create({cwd:
  $DSH_HOME/siriaiultra-workspace})` 建，存回发现文件；以后都复用同一个。先
  `state({sessionId})` 拿 cursor，再 `prompt({requestId, sessionId, mode:"queue",
  content:[{type:"text",text}]})`，然后 `wait({sessionId, afterSeq: cursor,
  timeoutMs, maxMessages:8})` 到 `reason:"idle"`。`wait.output.records` 是最新在
  前的 assistant message；取第一条含 `content[].type==="text"` 的正文作为最终
  回复。`input-required` 说明 DSH 需要审批/提问，立刻 `cancel` 并报错给 Siri；超时也
  `cancel`。所有 ask 串在一个 Promise 队列里，保证同一会话一次只有一个 prompt。
- 自动换会话：`existingOrCreate` 先看 `ctx.workspaceRegistry.archivedSessionIds`
  是否含旧 id（归档的 Session 虽还能 `state`，但 `agent/pre-step` 会被
  ArchivedSessionGate 拒绝，不能继续跑）；如果归档，或者 `state` 报
  `session/not-found`（被删），就清掉 sessionId、重新 `create`，写回发现文件。
  所以删除和归档都只影响刚才那段记忆，下一次 Harness 模式 Siri 提问自动接上新会话。
- 回复转成普通 `choices[0].message.content` OpenAI JSON，`siri-llm` 的现有
  `extractReply` 会把它包进原来的 SSE。没有工具调用和流式响应，所以写作/画图
  这些依赖特定输出格式的 Siri 功能暂不保证；视觉要等把图片转成 DSH 的
  `prompt.content` 图片 part 后再接。

### SiriAIUltra 侧

- `HarnessBridge.swift` 从 `SIRIAIULTRA_DSH_BRIDGE_FILE`、`DSH_HOME`、当前控制台
  用户的 `~/.dsh/`、`/Users/*/.dsh/` 等候选位置读取发现文件；只接受
  `http://127.0.0.1|localhost|::1:<port>/api/siriaiultra...`（回环限制，避免被
  本机别的文件指向外部）。
- 每次 Siri request route 看到候选后，用 `URLSession` 1.5 秒超时请求
  `/status`，并核对 `bridge=siriaiultra` 和 `protocol=1`。通了才把本次 JS 调用
  的 `$persistentStore.read("SiriAIUltraSettings")` 用一个 `storeOverrides` 闭包覆盖
  成：`Provider=relay, RelayURL=<base>/v1, RelayKey=<token>,
  RelayModel=siriaiultra-harness, RelayFormat=openai, Timeout=110`。这是
  `JSContextBridge.invoke` 新增的 per-session override，不写 `SiriAIUltraSettings.dat`。
- `dsh-plugin/client.js` 把「SiriAIUltra」注册为 `settings.section`（order 22）：
  通过 DSH 同源、用现有 owner 登录保护的 `/api/siriaiultra-ui/{state,backend}`
  读状态、改 `backend`。选「自有模型」时，`HarnessBridge` 会看到 `backend=direct`
  并跳过 overlay，走原来的请求路径使用面板里的模型；「打开 SiriAIUltra 控制面板」
  指向 `https://oauth2-open.qianwen.com/gateway/oauth/banned`，在默认浏览器打开
  现有面板（没有 iframe/第二套设置 UI）。`settings.section` 标签为「SiriAIUltra」。
- 探测失败（DSH 没开、插件停用、文件不存在/旧端口）也走原来的请求路径，使用
  面板保存的模型配置。没有任何 SiriAIUltra 模型配置被改写。
- `siri-llm` 的 Timeout 会被 clamp 到 110 秒；桥接侧默认等待 100 秒（也接受
  `siriaiultra_timeout_ms`，5–100 秒）。超出或审批会取消当前 turn 并回错误。

## 品牌命名与数据迁移

- 品牌字样统一为 `SiriAIUltra`，包括可见界面名（原来的中文品牌名也已替换）、
  web/JS 文件名（`dist/SiriAIUltra.*.js`）、`bundleOptions` 入口名、Swift 里的
  bundle 名，以及 `SiriAIUltraSettings` / `SiriAIUltraSessions` /
  `SiriAIUltraPanelToken` / `SiriAIUltra` / `SiriAIUltraImage_` 这些本地存储键。
  上游目录名 `第三方源码/siri-llm`、拦截 URL 前缀 `/siri-llm/` 和
  `@nsnanocat` 包的依赖名保留，因为它们属于协议/上游路径。
- 老存储键不能直接丢：`KeyValueStore.init` 在 store 或 settings vault 目录第一次
  被打开时，把旧品牌前缀的 `.dat` 文件（`Siri` + `LLM` 前缀）一次性移动成
  `SiriAIUltra... .dat`（目标存在则跳过）；安装器还会删掉资源目录里不在
  `Const.bundleNames` 的旧 `.js` 文件。迁移只改文件名，不改文件内容和权限。
  安装日志实测迁移了 4 个键，旧会话、设置、panel token、状态都还在。

## 已验证的路径

- 原生 Xcode 构建（Xcode 自动创建的 scheme，`BuildProject` 通过）。
- universal Release：`Native/bin/SiriAIUltraNative`（arm64 + x86_64）。
- 真实安装：hosts 写入、LaunchDaemon `running`、443 TLS、系统信任的 302/200 设置面板。
- 设置面板 API 的 save/state 正常，保存的 relay 配置立即生效。
- 同构 Siri HTTPS 请求：文字 SSE、追问、创作、视觉、画图（包括图片 URL 下载和
  本地图片字节返回）、账号、未命中路径透传。
- 原生 `restore`：清理 hosts/plist/app/CLI/证书信任，DNS 立即恢复。
- 面板「聊天记录」：`state.chatHistory` 给出按会话分组的数据；Safari 里点侧栏
  「聊天记录」后标题/高亮与其他页面一致，卡片标题为第一条用户消息，展开可见
  发送和回复正文，没有跳到二级页面。
- DeepSeek Harness 桥接：本机 DSH 安装并启用 `siriaiultra-dsh-bridge` 后，
  `/api/siriaiultra/status` 200；两次 `/v1/chat/completions` 返回同一个固定
  sessionId，第二次答出了第一次让它回复的「桥接测试成功。」。通过本机
  HTTPS 发同构 Siri 请求 `POST /v1/sessions/siri-harness-e2e/responses` 得到
  200/12 帧 SSE，最终 content 也是「桥接测试成功。」，daemon.log 出现
  `[harness] 使用 DeepSeek Harness 会话 …`；请求后 `SiriAIUltraSettings` 的
  Provider 仍为 relay，RelayURL/RelayModel 没有被覆盖成 loopback/harness。
- DSH 设置页：在 DSH Desktop 的设置侧栏实际点开「SiriAIUltra」页，显示桥接
  在线、固定会话已建立、后端按钮；点「SiriAIUltra 自有模型」后选中状态改变，
  discovery 文件 `backend=direct`，Siri 同构请求日志只出现 `[local] request
  …siri-direct-e2e…`（没有 harness）并回答「直连通」；切回 DeepSeek Harness 后
  `backend=harness`，日志出现 `[harness] 使用…同一个 session…` 并回答「切回成功。」。
  设置页的「打开 SiriAIUltra 控制面板 ↗」点击后 Safari 打开了「SiriAIUltra」。
  测试结束后后端恢复为 `harness`。

未验证：真实 Siri 语音/界面触发（本机 Siri AI 当时不可用）。
