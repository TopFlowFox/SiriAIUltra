# SiriAIUltra

不依赖 Node.js，也不依赖 Surge / Loon / Quantumult X / Stash / Shadowrocket 的 macOS Siri 本地模型网关。

这是 **原生 Swift 版**：Swift 负责 HTTPS 服务、TLS、证书、hosts、持久存储、DNS 透传、LaunchDaemon、安装和还原；上游 `siri-llm` 1.6.2 的构建产物在 macOS 自带的 **JavaScriptCore** 中运行，所以不需要安装 Node。首次在 Mac 上安装、使用、一键还原都不需要 Node。

## 功能

和上游 siri-llm 1.6.2 对齐：

- Siri 对话、发送“问千问……”时去掉唤起词、本地会话追问
- 写作工具的「撰写」（正文 + 三条修改建议）
- 相机视觉智能
- 通过对话模型调用 `generate_image` 工具画图；图片存在本地字典，用本机图片 URL 交回 Siri
- 设置页账号名（模型名 / 余额）
- 网页设置面板：模型、密钥、自定义服务商、提示词、测试连接、模型列表、画图测试
- 设置面板侧边栏的「聊天记录」页：显示最近 Siri 对话的发送与回复正文
- 可选的 DeepSeek Harness 桥接：装好仓库里的 `dsh-plugin/` 后，Siri 的提问固定转给 Harness 里的同一个会话，模型直接用 Harness 已配置的模型和密钥
- 未命中的千问主机路径会透传回真实千问服务器

## 命名

项目里的品牌字样、界面标题、存储键和协议脚本文件名统一为 **SiriAIUltra**。旧品牌前缀的本地存储键会在第一次读取时自动迁移成新前缀，旧 JS 资源会在安装时清掉。上游目录 `第三方源码/siri-llm/`、其中的 README 里的上游项目名和拦截路径 `/siri-llm/` 保留原样，它们是上游包的路径，不是界面品牌。

## 界面语言

控制面板和 DeepSeek Harness 设置里的「SiriAIUltra」页都支持简体中文、English、日本語、한국어。默认跟随系统语言（`navigator.languages`），也可以在界面语言下拉里手动选择。控制面板的入口在「设置 → 通用」，选择保存在浏览器的 `SiriAIUltraLang`；DSH 页的下拉在标题下面，选择保存在 `siriaiultra-language`。

控制面板翻译在 `src/web-i18n.mjs`，由 `web-page.mjs` 随启动数据传进页面；界面里动态拼出来的成功次数、耗时等也会跟着翻。控制面板里的「卸载后保留设置与密钥」卡片（Swift 注入）也会读取当前界面语言。

## 系统要求

- macOS 27.3 或更新版本，且系统 Siri 已接入千问、Apple Intelligence 的 Siri AI 已启用。
- 安装需要管理员授权：写 `/etc/hosts`、系统钥匙串信任和 `/Library/LaunchDaemons`。macOS 仍会要求输入 Mac 登录密码和/或触控 ID；这一步无法由任何程序静默跳过。
- 自己的模型 API Key／可访问的 OpenAI 兼容服务，**或者** Harness 桥接（用 Harness 里已配置的模型，SiriAIUltra 面板不用再填模型）。
- **不需要 Node.js。** 仓库的 `Native/bin/SiriAIUltraNative` 是已构建的 universal（arm64 + x86_64）Release 二进制。要从源码重新构建则需要 Xcode（见下）。

## 交互式管理（一键安装 / 卸载）

```bash
# 在 Finder 中双击 一键管理.command，或在终端里：
./一键管理.command
```

脚本会显示当前状态和菜单：`1` 安装 / 更新，`2` 卸载 / 还原（是否保留模型设置和密钥由设置面板开关决定，默认保留），`3` 查看完整状态，`4` 彻底卸载（连设置和密钥一起删），`0` 退出。卸载前会再确认一次；操作后会回到菜单，可以马上再选 `1` 装回来。

选 `1` 安装 / 更新成功后，会自动用默认浏览器打开一次控制面板（走 `launchctl asuser` 到控制台用户的 GUI 会话）。脚本里做自动化安装可以给 `SiriAIUltraNative install` 加 `--no-open` 跳过这次打开。

选 `1` 时调用 `Native/bin/SiriAIUltraNative install --resources 第三方源码/siri-llm/dist`。安装器会自己通过 `execv /usr/bin/sudo` 重新执行，保持终端 TTY 正常提示密码，然后：

1. 停掉正在运行的旧服务、确认 443 端口空闲；
2. 把 `SiriAIUltraNative` 和四个协议资源复制到 `/Library/Application Support/SiriAIUltra/app/`；
3. 生成或复用 `SiriAIUltra Local CA` 和三个千问主机的服务器证书；生成 TLS 使用的 `identity.p12` 并写入仅 root 可读的 `var/certs/`；
4. 如需要，把 CA 加入系统钥匙串 SSL 信任（会弹系统认证窗口）；
5. 写带标记的 `/etc/hosts` 托管块，刷新 DNS；
6. 写 `com.neartop.siriaiultra.plist` LaunchDaemon 并启动；
7. 等 443 端口起来后，写 `/usr/local/bin/siriaiultra` 启动器。

安装后打开设置面板（hosts 已经接管，下面这个地址会到达本机服务）：

<https://oauth2-open.qianwen.com/gateway/oauth/banned>

或运行：

```bash
siriaiultra open
```

在面板的「模型」页选服务商、填 API Key、点测试、保存。配置保存在
`/Library/Application Support/SiriAIUltra/var/store/SiriAIUltraSettings`，后续请求立即生效。

设置面板的「设置」页有一个开关「卸载后保留设置与密钥」（默认开启）。开启时，卸载会先把这份 `SiriAIUltraSettings`（模型、地址、API 密钥、提示词等）复制到 `/Library/Application Support/SiriAIUltra.settings/SiriAIUltraSettings.dat`（root 700/600），然后才删除应用目录；重新安装时会自动读回 store，不需要重新填写。关闭时，卸载会删掉密钥和设置，重装不会恢复。

这个开关自己保存在独立的本机文件里，所以关掉之后即使卸载重装，仍然是关闭状态。开关状态和密钥文件只在本机读写，**不会上传到网络或同步到其他设备**；它们不会被任何远程请求发送。模型调用时，API Key 仍只像平常一样作为鉴权头发送给你自己选择的服务商。重装后 PID 会变是正常的——卸载停掉旧进程，安装又启动了一个新进程。

也可以在安装时用 CLI 直接写设置（原生 Swift CLI 支持同样的便捷参数）：

```bash
./Native/bin/SiriAIUltraNative install --resources ./第三方源码/siri-llm/dist \
  --provider deepseek --api-key "$DEEPSEEK_API_KEY"

# 自定义 OpenAI 兼容中转
./Native/bin/SiriAIUltraNative install --resources ./第三方源码/siri-llm/dist \
  --provider relay --base-url 'http://127.0.0.1:11434/v1' --model qwen3 --api-key ''

# 直接写 siri-llm 的设置名
./Native/bin/SiriAIUltraNative install --resources ./第三方源码/siri-llm/dist \
  --set Provider=deepseek --set DeepSeekKey=sk-...
```

> 需要重新安装时，也可以运行已安装的 `/usr/local/bin/siriaiultra install`；它会从当前安装副本中复制资源。

## 卸载 / 还原

```bash
siriaiultra restore
# 或者
./Native/bin/SiriAIUltraNative restore
# 或在 一键管理.command 菜单里选 2（按面板开关决定，默认保留）
# 如果想连密钥和设置一起删除：
./Native/bin/SiriAIUltraNative restore --purge-settings
# 或在菜单里选 4（彻底卸载）
```

原生 Swift 的 `restore` 会：

1. `launchctl bootout system/com.neartop.siriaiultra`，删除 plist；
2. 精确恢复安装前的 `/etc/hosts`（如果安装后用户改过 hosts，则只删除标记块）；结束并重启 mDNSResponder 刷新 DNS；
3. 用 `security remove-trusted-cert` / `delete-certificate` 移除 `SiriAIUltra Local CA` 的信任和钥匙串条目（会弹系统认证窗口）；
4. 只删除带 `SiriAIUltra CLI launcher` 标记的 `/usr/local/bin/siriaiultra` 启动器；
5. 如果面板开关开着（默认），先把 `SiriAIUltraSettings` 复制到 `/Library/Application Support/SiriAIUltra.settings/` 留着重装用；关着则直接丢弃。`--purge-settings` / 菜单 4 则会删掉这份保留（连开关状态一起清掉）；
6. 删除 `/Library/Application Support/SiriAIUltra/`（应用、证书、设置、会话、图片、日志）；
7. 再刷新一次 DNS。

开关开着时，`restore` 只保留 `SiriAIUltraSettings`（含模型选择、API 密钥、提示词等），不保留会话记录、图片、面板 token；下次 install 会自动恢复设置。策略开关（`KeepSettingsOnUninstall`）保留在 vault 里，不会被重新安装删掉；`SiriAIUltraSettings.dat` 被安装取回后会移走。想彻底清干净（包括开关状态）用 `restore --purge-settings`，或在管理菜单选 `4`。

不修改系统代理、PAC、VPN 或 Network Extension；不会碰其他证书或项目源码。

## 安装改动了什么

| 位置 | 内容 | 还原 |
| --- | --- | --- |
| `/etc/hosts` | 三个千问主机的 `127.0.0.1` 映射（带标记块） | 安装时保存原文；`restore` 精确恢复或只删标记块 |
| 系统钥匙串 | `SiriAIUltra Local CA` 和 SSL 信任 | 按 CA 指纹/Common Name 移除 |
| `/Library/LaunchDaemons/com.neartop.siriaiultra.plist` | 以 root 启动 `SiriAIUltraNative daemon` | 卸载并删除 |
| `/Library/Application Support/SiriAIUltra/` | 二进制、协议资源、证书、store、日志 | 整个删除 |
| `/Library/Application Support/SiriAIUltra.settings/` | 卸载后保留的 `SiriAIUltraSettings`（模型设置与 API Key）及保留开关 | 开关默认开启；关闭时不保留密钥；restore --purge-settings / 菜单 4 全删 |
| `/usr/local/bin/siriaiultra` | 一个调用原生可执行文件的 sh 启动器 | 只删带本项目标记的启动器 |

## 和其他改 hosts 的 App 一起用

守护进程里有 `HostsGuard`：每秒检查一次 `/etc/hosts`。发现托管块被删掉、缺行或被改写时，连续两次确认后会把它重新并回当前 hosts，并刷新 DNS。其他 App 写的条目会保留，不会被覆盖。

所以其他 App 可以照常修改 hosts，包括整份重写：只要它不把 `prod-yabuli.qianwen.com`、`oauth2-open.qianwen.com`、`yabuli-sh-prod.oss-cn-shanghai.aliyuncs.com` 这三个域名映射到别的 IP，托管块会在约两秒内自动补回来，SiriAIUltra 不用重装。

两个边界：如果另一个工具也给这三个域名写别的 IP，重复映射会互相打架，这种情况需要改用本地 DNS 方案；如果另一个 hosts 管理器也监视文件、每次被改就立刻改回去，可能形成抢写循环。普通 hosts 切换、开发工具、hosts 管理器的单次修改不受影响。

`siriaiultra restore` 会先停掉守护进程再处理 hosts，所以自愈机制不会把已还原的托管块加回来。

## 侧边栏「聊天记录」页

面板侧边栏已集成第 6 个正式页面「聊天记录」，和概览 / 模型 / 提示词 / 接管 / 设置共用同一套页面壳、侧栏高亮、标题、卡片和展开组件；不会跳到站外或二级页面。每个会话是一张可折叠卡片，**标题就是这段会话第一条用户发送的内容**；展开后按原顺序显示「发送」和「回复」，按最后回复时间倒序排列。

- 数据来自 `SiriAIUltraSessions`：最多 6 段、每段最多 24 条消息、约 1 小时后不再用于追问；重启服务不清，但卸载会清。
- 只显示文字消息；图片 part 显示成 `[图片]`，不把图片 base64 填进页面。写作、画图、视觉请求不写入这个会话存储。
- 后端在 `buildView()` 里新增 `chatHistory`（`session.mjs:listConversations`），只发文字和图片占位；沿用面板现有的令牌保护，不新增公开接口。`web-client` 通过原有 `state` 接口拿到它，用原有卡片/折叠组件渲染。
- 为做这个页面，改了 vendored 的 `web-client.mjs`、`web-api.mjs`、`session.mjs`、`web-style.mjs`，并用上游 esbuild 重新生成 `dist/SiriAIUltra.web.js`；原先那个独立的 `/siri-llm/history` 页面和注入脚本已经删掉。

## DeepSeek Harness 桥接（可选，`dsh-plugin/`）

仓库自带一个 DSH 插件：`dsh-plugin/`。它不改变 Siri 的协议，只把 `SiriAIUltra.request.js` 的模型调用临时指到本机 Harness 的桥接接口。模型和密钥使用 Harness 自己的设置（默认模型、预设等），SiriAIUltra 的控制面板不用再填模型。

在 DSH 当前会话里，把项目路径交给 AI 执行即可：

> 请把 `<项目目录>/dsh-plugin/` 作为本地 DSH 插件安装到当前 profile 并启用。

也可以在 DSH 的插件管理里选择本地目录 `dsh-plugin/`。装好并启动/重载 DSH 后：

- 插件在 DSH 已有的本地 Web 服务上登记 `/api/siriaiultra`，把端口、随机令牌和固定会话号写到 `~/.dsh/siriaiultra-bridge.json`（权限 600）。不另开公网端口。
- SiriAIUltra 每次处理 Siri 请求前读这个文件并 `GET /status` 探测；通了就给本次 `SiriAIUltra.request.js` 的内存设置覆盖成 `Provider=relay`、`RelayURL=<base>/v1`、`RelayKey=<随机令牌>`、`RelayModel=siriaiultra-harness`、`Timeout=110`、`HarnessSessionId=<固定 Harness 会话号>`。**不写回 `SiriAIUltraSettings.dat`**，控制面板里原来的模型/密钥保持不动。
- 所有 Siri 对话的提问都发给插件保存的**同一个 DeepSeek Harness 会话**：Siri 自己换会话、一小时过期、插件或 Harness 重启都不会换。如果这个会话在 Harness 里被**删除或归档**，下一次 Siri 提问（Harness 模式下）会自动新建一个并继续固定使用新会话，不会默默回到旧会话。插件同一时间只处理一个提问，后一个排队等前一个完成，避免回复串。
- 插件只取 Siri 请求里最后一条 user 消息：文字和图片按原顺序送进 Harness（图片的数据 URL 变成 DSH 的图片附件，会话里能直接看到截图）；Harness 的最终 assistant 文字按 OpenAI 兼容响应返回，再由 `SiriAIUltra.request.js` 包成原来的 Siri SSE。截图体积上限跟 Swift 入口一致，是 16 MB。
- Harness 模式下，Siri 的本地聊天记录也用固定 Harness 会话号作键，不再用每条 Siri 请求自己的临时会话号；多轮提问会累加在「聊天记录」的同一张会话卡里（`SiriAIUltraSessions[HarnessSessionId]`），直到该 DSH 会话被替换。旧的按消息拆开的记录没有来源标记，保留原样，不会硬混进自有模型的历史。
- 控制面板侧边栏新增「连接」页（`/siri-llm/api/connection`，只接受本机 panel token）：读取 DeepSeek Harness 桥接的在线/固定会话/空闲或排队状态，并可在 **DeepSeek Harness** 与 **SiriAIUltra 自有模型** 之间切换；切换复用插件的 `/api/siriaiultra/backend`，写入同一个 `backend` 字段。Harness 在线时概览顶部显示 `Harness / DeepSeek Harness / 已连接`，密钥行显示「Harness设置」链接到连接页，设置页账号名行仍显示模型名称。
- **DeepSeek Harness 桌面版**的设置里会多出「SiriAIUltra」一页：显示桥接/固定会话状态；「Siri 使用哪个后端？」可以在 **DeepSeek Harness** 和 **SiriAIUltra 自有模型** 之间即时切换；下面的「打开 SiriAIUltra 控制面板 ↗」会在默认浏览器打开现在的设置面板。选自有模型后去控制面板的「模型」页配置 Provider、API Key 和模型。切换会写进 `~/.dsh/siriaiultra-bridge.json` 的 `backend` 字段，不用重启 DSH 或 SiriAIUltra。
- 也可以停用/卸载插件（或退出 DSH）→ `/status` 探测失败 → SiriAIUltra 自动回退到控制面板里已有的模型设置。两种方式都不会改写控制面板里保存的模型设置。
- 普通 Siri 对话的文字和截图已接；视觉智能、写作工具和画图还没有专门的格式适配。单次等待上限约 100 秒；如果 Harness 正在等审批或提问（`input-required`），桥接会取消这一轮并返回 502，Siri 显示「DeepSeek Harness 正在等待审批或提问，请到 Harness 处理后再问。」。DSH 必须一直运行着。

## 原生 Swift 结构

```text
Native/
  project.yml
  SiriAIUltraNative.xcodeproj
  SiriAIUltraNative/
    Main.swift             CLI（install / restore / status / logs / open / daemon）
    Installer.swift        hosts/证书信任/LaunchDaemon/CLI 安装器和还原
    Certificates.swift     LibreSSL 生成 CA、服务器证书、p12 identity
    Hosts.swift            hosts 标记块解析
    HTTPServer.swift       NWListener TLS 服务、HTTP/1.1 解析、路由、图片返回
    HarnessBridge.swift    发现 DSH 插件、探测 /status、给一次请求覆盖 Relay 设置
    Forwarder.swift        dig 公共 DNS + NWConnection TLS 透传未命中路径
    JSBridge.swift         JavaScriptCore 宿主（$request / $done / $persistentStore / $httpClient）
    Store.swift            与 siri-llm 兼容的键值文件存储
    HTTPCommon.swift       HTTP 请求/响应的解析与序列化
    Process.swift          子进程、日志、文件工具
    Constants.swift        主机名、路径、常量
  bin/SiriAIUltraNative   构建好的 universal Release 可执行文件
  dsh-plugin/             DSH 宿主插件：本地桥接接口、固定会话、状态/排队
```

原生服务只监听 `127.0.0.1:443`，对外不开放端口。TLS identity 从 `var/certs/identity.p12` 用 `SecPKCS12Import(kSecImportToMemoryOnly=true)` 读取到进程内存，不额外导入钥匙串。

请求路径：

| 请求 | 处理 |
| --- | --- |
| `prod-yabuli.qianwen.com` 的 `/v1/sessions/<可选会话号>/responses` | JSCore 执行 `SiriAIUltra.request.js` |
| `oauth2-open.qianwen.com/gateway/oauth2/me` | JSCore 执行 `SiriAIUltra.account.js` |
| `oauth2-open.qianwen.com/gateway/oauth/banned` 和 `/siri-llm/**` | JSCore 执行 `SiriAIUltra.web.js` |
| `yabuli-sh-prod...` 的 `/yabuli/image-generation/prod/final/siri-llm/<hex>.<png\|jpg\|webp>` | Swift 直接读取存储里的图片分块并返回，不经过 JS |
| 同主机其他路径 | Swift `UpstreamForwarder` 透传真实千问服务器 |

为什么用 JavaScriptCore：协议事件、供应商适配、提示词和设置面板后端都在上游 `dist` 里，并且已有大量测试；Swift 宿主负责网络、安全、系统集成，JSCore 负责运行这四份上游构建产物。`project` 不引入任何 npm/CocoaPods 依赖，只链接系统 `Network`、`Security`、`JavaScriptCore` 框架。**不安装、不启动 Node。**

当前实现的一个明确取舍：**这不是把 siri-llm 的协议代码逐行翻译成 Swift**。它仍然是 Swift 原生宿主 + 系统 JavaScriptCore 运行上游 JS 构建产物；如果以后要求“没有任何 JS 文件的纯 Swift 协议实现”，需要再重写 request/SSE/供应商/设置页这一层。

### 关键细节

- 原生 `$httpClient` 用 `URLSession`；对 `binary-mode` 的响应，通过 JS 的 Uint8Array 构造器返回字节，图片下载由此走通。
- `$persistentStore` 的键值文件名/格式与上游 siri-llm 一致，会话、设置、图片都走同一套文件存储。
- 服务进程没有 Node；`siriaiultra` 启动器现在 `exec '/Library/Application Support/SiriAIUltra/app/SiriAIUltraNative' "$@"`。
- `ensureAdminOrReexec` 通过 `execv("/usr/bin/sudo", ...)` 把当前进程替换为 sudo，保持终端 TTY，密码不回显；之前用 `Process` 套 sudo 会导致终端输入状态异常，已弃用。
- 系统 DNS 的普通查询可能拒绝（本机测试时出现过），透传用 `dig @223.5.5.5/223.6.6.6/119.29.29.29/8.8.8.8` 查询公网 A 记录，再按真实 IP 建 TLS 连接并设置真实 SNI，避免 `/etc/hosts` 回环。
- DNS 缓存刷新用 `dscacheutil -flushcache` + `killall -9 mDNSResponder`；macOS 27.3 上只发 HUP 不保证 hosts 删除生效。
- `HostsGuard` 自愈：其他 App 整份重写 hosts 删掉托管块后，约两秒内自动合并补回；其他条目保留。

## 构建

用 Xcode 打开：

```bash
open Native/SiriAIUltraNative.xcodeproj
```

选择 `SiriAIUltraNative` scheme 构建。或者命令行：

```bash
./scripts/build-native.sh
```

脚本用 `xcodebuild`（Release、universal arm64+x86_64、关闭签名）构建，并复制到
`Native/bin/SiriAIUltraNative`。

工程由 [XcodeGen](https://github.com/yonaskolb/XcodeGen) 的 `Native/project.yml` 生成；改完 Swift 源文件直接 Xcode 构建即可，新增文件后可执行 `cd Native && xcodegen generate` 重新生成工程。

## 已验证

在 2026-12-16 这台 Mac 上：

- Xcode 构建成功（`SiriAIUltraNative`，macOS 15+ deployment target）；Release 产物是 universal 二进制。
- 实际执行了原生安装：hosts、证书信任、LaunchDaemon `running`、443 本地 TLS 全部生效。
- `https://oauth2-open.qianwen.com/gateway/oauth/banned` → 302 → `/siri-llm/` 面板 200；设置面板 API 的 `/api/state`、`/api/save` 正常。
- 经设置面板保存 relay 配置后，用与 Siri 同构的 HTTPS 请求验证了：
  - 文字回答 SSE（`session.created` + delta JSON 正常）
  - 追问 `/v1/sessions/<id>/responses`
  - WritingTools 创作
  - 视觉智能带图片
  - 画图工具调用 → 下载模拟上游的图片 URL → 本地图片 URL 返回 33 字节 PNG
  - 账号接口 `/gateway/oauth2/me`
  - 未命中路径透传（结果与 `curl --resolve` 直连真实上游一致）
- 执行原生 `restore` 并授权系统证书信任后，hosts、plist、app、CLI、证书信任全部清除，DNS 立即回到公网解析；模型设置和密钥默认保留在独立 vault 里。
- 实测卸载保留设置：在面板保存一个测试密钥 → `restore` → `install` → `/api/state` 的 `saved` 列表恢复出 `Provider/RelayURL/RelayKey/RelayModel/SystemPrompt`，并以 root 读取 store 确认 `RelayKey` 和 `SystemPrompt` 的值与卸载前完全一致。测试完已用面板 reset 清空这些测试设置。PID 由 93825 变为 94108 是重启进程的正常结果。
- 在 Safari 实际打开设置页，点过新开关（可访问性状态 `AXSwitch=1` + 文案更新）；接口不带 token 返回 401。开关“开”走完整卸载/重装后，`saved` 列表完整恢复；开关“关”再卸载后，日志显示“控制面板的‘卸载后保留密钥’已关闭”，重装后 `saved=[]` 且开关仍保持关闭。测试结束后已把开关恢复为默认开启。
- 安装成功后的自动打开：实际走了一遍不带 `--no-open` 的安装，日志显示 `[panel] 已在默认浏览器打开控制面板`，Safari 自动出现了一个 `https://oauth2-open.qianwen.com/siri-llm/?t=…` 的控制面板窗口。
- 聊天记录页：`api/state` 返回 `chatHistory`（用本机一条真实 Siri 对话验证到 1 段会话，标题是用户首条消息，1 条发送、1 条回复，未含图片 base64）。Safari 实际点侧边栏的「聊天记录」按钮，页面在同一套壳里切换、选中高亮，卡片标题是发送内容，展开后显示发送/回复正文。上游测试更新到 6 个导航标签后 623 通过、0 失败、4 跳过。
- DeepSeek Harness 桥接：在本机 DSH `0.3.0-rc.2` 安装 `siriaiultra-dsh-bridge 0.1.0` 并启用，`GET /api/siriaiultra/status` 返回 200；连续两次 `POST /api/siriaiultra/v1/chat/completions` 使用同一个 session id，第二次答出了第一次让它回复的那句话。实际发与 Siri 同构的 `POST https://prod-yabuli.qianwen.com/v1/sessions/siri-harness-e2e/responses` 返回 200，SSE 最终内容为「桥接测试成功。」，daemon.log 有 `[harness] 使用 DeepSeek Harness 会话 …`。请求前后 `SiriAIUltraSettings` 的 Provider 仍是 relay、RelayURL/RelayModel 没有被覆盖成 loopback/harness。
- DSH 设置页：在 DSH Desktop 的设置侧栏实际点开「SiriAIUltra」页，显示桥接在线、固定会话已建立、后端按钮；点「SiriAIUltra 自有模型」后页面值切到 selected、`backend` 文件变为 `direct`，此时 Siri 同构请求日志只出现 `[local] request …siri-direct-e2e…` 并回答了「直连通」；切回 DeepSeek Harness 后 `backend` 为 `harness`，请求日志出现 `[harness] 使用…同一个 session…` 并回答「切回成功。」。设置页里的「打开 SiriAIUltra 控制面板 ↗」点击后 Safari 打开了「SiriAIUltra」控制面板。测试结束后后端恢复为 `harness`。
- 实测把整个托管块从 `/etc/hosts` 删掉并追加外部模拟条目：守护进程约两秒内补回托管块，外部条目完整保留。
- 品牌重命名：全仓库文字检索旧品牌名（包括中文界面名）为 0；上游 5 个 JS bundle 文件改名为 `SiriAIUltra.*.js` 并重建，634 项上游测试 630 通过/0 失败/4 跳过。升级安装时 4 个旧前缀的 store 键被自动迁移成新键（有安装日志），`api/state` 仍能读到已保存的 4 项设置和 4 段聊天记录；一次 Siri 同构 HTTPS 请求返回 200、内容为「改名成功。」。
- 界面本地化：在 Safari 的控制面板里用界面语言下拉实际切过 English、日本語、한국어，再切回「跟随系统」；导航、设置字段、Swift 注入的保留设置卡片和动态统计文案都随之切换，刷新后仍保留所选语言。DSH 桌面版的「SiriAIUltra」设置页在真实窗口里依次切到 English、日本語、한국어、再切回「跟随系统」，下拉和页面文案即时更新。新增 2 项界面语言测试（默认跟系统与显式选择、写入 `localStorage` 后重开保持）。
- Siri 截图转发：用与 Siri 同构的 `/v1/sessions/.../responses` 请求发送文字「请看这张截图……」和一张 640×360 的 JPEG，SSE 回复 `SCREEN-42`；固定 Harness 会话的 user message 里有文字和 `image` 附件（22801 字节），DSH 桌面版的无障碍树里出现「Siri screenshot，点击查看原图」图片和 `SCREEN-42`。另发一张 1200×800（534742 字节）的图回复 `LARGE-77`，确认超过旧的 256 KB 请求体上限也能走通。`node --test dsh-plugin/test/image-input.test.mjs` 3 项通过。
- Harness 聊天记录分类：安装更新后连发两条不带 Siri session id 的同构请求，`api/state` 的 `chatHistory` 顶端出现唯一的 `session-d73f07c7…` 会话，累计 4 条消息（2 问 2 答），不再各占一条；旧记录保留原样。Safari 的「聊天记录」页实际显示这张卡片展开后的两轮对话。连接页在 Safari 里实际用「SiriAIUltra 自有模型」切到 direct（`~/.dsh/siriaiultra-bridge.json` 的 backend 变为 direct），再切回 Harness；概览顶部即时显示 `Harness / DeepSeek Harness / 已连接`，密钥行是「Harness设置」，设置页账号名仍是模型名 `deepseek-v4.1-flash-1214`。

未验证的最后一环：这台 Mac 的「Siri AI.app」当前显示“Siri AI 不可用。请打开设置检查状态”，所以真实 Siri 语音/界面触发无法实测；上面是协议级验证。只要在系统设置里把 Siri AI 启用，直接对 Siri 说「问千问……」即可。

## 边界和风险

- 依赖 macOS 27.3 的千问 Siri 链路；AI 或系统更新可能改主机名/User-Agent/JSON 格式。请求被认不出时，JS 层会原样放行透传。
- 本地 HTTPS 服务只实现 HTTP/1.1；浏览器和 Siri 会回退到 HTTP/1.1（TLS 的 ALPN 也只宣告 http/1.1）。
- `Policy` 设置项在原生宿主中被忽略（没有代理客户端的策略组可路由），模型请求由 URLSession 走系统网络。
- 本地 CA 的私钥放在 root-only 的 `/Library/Application Support/SiriAIUltra/var/certs/`。能拿到它的人可以签发被本机信任的证书；不用时建议 `restore` 清掉，不要把 CA/私钥发给别人。
- 不是模型官方接口，且会改写 Siri/千问流量，仅供学习交流，是否符合服务条款请自行判断。
- 新系统上的 Siri 证书固定/沙盒行为尚不可知；当前依赖 macOS 信任用户导入的本地 CA。

第三方来源和许可见 [THIRD_PARTY_NOTICES.md](</Users/neartop/SiriAIUltra/THIRD_PARTY_NOTICES.md>)；本项目 MIT 许可见 [LICENSE](</Users/neartop/SiriAIUltra/LICENSE>)。
