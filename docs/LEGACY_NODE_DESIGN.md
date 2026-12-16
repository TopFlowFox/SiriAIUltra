# 设计说明

> 这是旧版 Node 宿主的设计说明，仅供对照。原生 Swift 版设计见 [DESIGN.md](</Users/neartop/SiriAIUltra/docs/DESIGN.md>)。

## 目标

在 macOS 上做到和 `siri-llm` 相同的效果，但不安装、不依赖第三方代理 App。

最小可行的组成是：

1. 一个本地 HTTPS 服务：只监听 `127.0.0.1:443`；
2. `/etc/hosts` 把三个千问主机指到 `127.0.0.1`；
3. 一个只被这台 Mac 信任的本地 CA；
4. 一个带自启的 root LaunchDaemon；
5. 能把这些东西一键装回去、也能一键还原的脚本。

## 请求路由

上游 `Siri.LLM.sgmodule` 的五条规则被原样翻译成路由表（[src/runtime.mjs](</Users/neartop/SiriAIUltra/src/runtime.mjs>)）：

| 主机 + 路径 | 执行的构建产物 |
| --- | --- |
| `prod-yabuli.qianwen.com` 的 `/v1/sessions/<optional session>/responses` | `SiriLLM.request.js` |
| `oauth2-open.qianwen.com` 的 `/gateway/oauth2/me` | `SiriLLM.account.js` |
| `oauth2-open.qianwen.com` 的 `/gateway/oauth/banned` 或 `/siri-llm/**` | `SiriLLM.web.js` |
| `yabuli-sh-prod.oss-cn-shanghai.aliyuncs.com` 的 `/yabuli/image-generation/prod/final/siri-llm/<hex>.<png\|jpg\|webp>` | `SiriLLM.image.js` |

同一主机下不匹配的路径需要透传。`/etc/hosts` 把整个主机指到了回环地址，所以透传
时不能再用系统解析，否则会连回自己。`forwardToUpstream()` 用 `dns.resolve4/6`
拿到公网地址，再把 `https.request` 的 `lookup` 固定到这些地址，用原始主机名作
SNI，并流式转发请求/响应。

命中的路径会把请求体读进内存（上限 16 MB）。上游返回 `{}` 时也走透传；这时因为
请求流已经读掉，需要把 Buffer 重放给上游。`Content-Length` 会按重放 body 重算。

## Surge 兼容宿主

`src/shim.mjs` 直接执行上游 `dist/` 的压缩单文件脚本。它们是一个已经打包好的
IIFE，只依赖 Surge 的全局变量，不依赖 Node 的 require。

宿主提供的全局：

- `$request`：本次请求的 `{ url, method, headers, body }`
- `$argument`：本次请求所用的参数 JSON 字符串（含 siri-llm 的默认值）
- `$done(payload)`：上游结束脚本时调用的函数
- `$persistentStore.read/write`
- `$httpClient.get/post/...`
- `$notification.post`
- `$environment["surge-version"]`、`$script.startTime` 等识别/日志用值

并发隔离：每次调用脚本都跑在 `AsyncLocalStorage` 的上下文中，`$request`、
`$argument`、`$done` 通过全局 getter 读取当前上下文。这样同时有多个 Siri 请求时
不会串请求；上游脚本在第一次 await 之后回调 `$done` 时，ALS 上下文也会跟着异步
调用链传过去。

`$httpClient` 用 Node 的 `fetch` 实现，支持字符串/二进制响应、超时和 auto
redirect；原 Surge 的 `policy` 字段被忽略（见 README 的边界）。上游的
`fetchWithRetry`（断流/503 重试一次）仍然照常工作。

持久存储：`$persistentStore` 是一个键一个 JSON 字符串文件，放在
`/Library/Application Support/SiriAIUltra/var/store/`，目录 700、文件 600。
这与 Surge 的语义一致：值都是字符串，路径键 `@key.path` 由 util 自己处理。
`SiriLLMSettings`、`SiriLLM`（状态）、`SiriLLMSessions`（追问）、
`SiriLLMImage_<id>`（图片分块）、`SiriLLMPanelToken`（面板令牌）全部共用同一个 store。

默认参数来自上游 `src/arguments.mjs` 的 `ARGUMENTS`，在 Node 导入时生成一份 JSON，
作为每次调用的 `$argument`。`SiriLLMSettings` 里保存的值会覆盖这些默认值，和原模块
参数/面板设置的关系相同。

## 配置入口

`siriaiultra install` 的 `--provider / --api-key / --model / --base-url /
--api-format` 是把常用服务商的参数写进 `SiriLLMSettings` 的糖衣；`--set NAME=VALUE`
直接写 siri-llm 的设置名。不传这些选项时，用浏览器打开设置面板配置即可。

设置面板没有重写：入口 `/gateway/oauth/banned`、令牌、页面外壳、API 都来自上游
`dist/SiriLLM.web.js`，所以模型列表、连接测试、画图测试、提示词编辑、自定义服务商
的行为与上游一致。

## 证书

`src/certs.mjs` 用 `/usr/bin/openssl`（LibreSSL）生成：

- 名为 `SiriAIUltra Local CA` 的 CA（RSA 2048，5 年）；
- 一张 SAN 包含三个千问主机的服务器证书（RSA 2048，825 天）。

服务器私钥和 CA 私钥都是 600，证书目录 700。安装把 CA 用
`security add-trusted-cert -d -r trustRoot -p ssl -k /Library/Keychains/System.keychain`
加入 admin 信任设置；`security verify-cert ... -p ssl -s prod-yabuli.qianwen.com`
确认系统真的信任它。安装时若已有旧证书和旧信任，会先 `remove-trusted-cert -d`、
再按 SHA-1/Common Name 删除钥匙串条目，避免留下指向旧 CA 的 stale trust。

## 安装和还原的不变量

### 安装

1. 检查 hosts 里是否有指向别处的千问主机映射；有冲突则拒绝安装。
2. 停掉旧服务；等待 443 空出来，防止 launchd `KeepAlive` 重启风暴。
3. 首次安装把 `/etc/hosts` 原样保存到 `var/hosts.original`；重复安装不覆盖。
4. 复制运行时副本到 `/Library/Application Support/SiriAIUltra/app`，并把当前
   正在运行安装脚本的 Node 可执行文件复制到 `app/runtime/node`。之后 LaunchDaemon
   用这个 Node 启动，`/usr/local/bin/siriaiultra` 也是一个用该 Node 启动
   `app/bin/siriaiultra.mjs` 的最小 sh 启动器；两者都不再依赖系统 PATH 里的 Node。
5. 移除旧 CA 信任/条目，生成或复用证书，信任新 CA 并用系统安全框架验证。
6. 写 hosts 托管块并刷新 DNS；写模型设置（如有）；写 LaunchDaemon 并 bootstrap；
   等到 127.0.0.1:443 用 CA 校验通过后才算成功。
7. 写 CLI 启动器，写 `install.json`。

任何一步失败都会自动调用 `restore()` 回滚本次安装（可能影响上一次已安装版本；
重新安装前请知悉）。

### 还原

`restore()` 可重复执行，顺序为：

1. `launchctl bootout system/com.neartop.siriaiultra`，删 plist；
2. 如果备份存在，并且当前 hosts 正好等于 `applyManagedBlock(原始内容)`，就逐字写回
   原始内容；如果用户后来改过 hosts，则只删掉带标记的托管块，保留其他修改；
3. 用旧 CA 文件 `remove-trusted-cert -d`，按指纹和 CN 删除系统钥匙串里的本 CA；
4. 只删带 `SiriAIUltra CLI launcher` 标记的 `/usr/local/bin/siriaiultra`
   启动器，或指向本项目 app 副本的旧版软链接；
5. 删除 `/Library/Application Support/SiriAIUltra` 整个目录（运行时、证书、状态、
   日志、保存的 API Key）；
6. 再刷一次 DNS。

macOS 27.3 上实测：只执行 `dscacheutil -flushcache` 和 `killall -HUP mDNSResponder`
不会让 hosts 的删除生效——文件里的映射已经没了，`dns.lookup` 仍返回旧的
`127.0.0.1`。现在 `flushDns()` 会 `killall -9 mDNSResponder`，由 launchd 立即
拉起新进程；这一步在安装和还原后都会执行。

它不触碰：系统代理设置、PAC、VPN/Network Extension、其他证书、其他 LaunchDaemon、
项目源码、`第三方源码`。

## 测试策略

测试不用 root、不写真实 `/etc/hosts` 或 System keychain：

- `test/certs.test.mjs` 用 `ensureCertificates(tempDir)` 跑 LibreSSL 并检查 SAN/权限。
- `test/runtime.test.mjs` 用临时证书在 `127.0.0.1:<random port>` 起真正的
  `startBridge()`，通过指定 `ca`、`servername` 的 HTTPS 客户端发真实 TLS 请求；
  `http://127.0.0.1:<random port>` 上跑 OpenAI 兼容假上游，验证上游 `dist` 的完整
  Siri 协议路径（文字、追问、创作、视觉、画图、web/account）。
- 透传用注入的 `forwardRequest` 单元测试请求体重放和非目标路径行为。

未自动化的部分：真实 macOS Siri 是否走 `/etc/hosts`、系统 Siri helper 是否接受
本地 CA，以及 launchd/keychain 的真实系统调用——需要管理员密码，安装后用
`siriaiultra status` / `sudo siriaiultra logs` 联调。
