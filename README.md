# SiriAIUltra

让 Mac 上的 Siri 用你自己的模型：对话、写作工具、相机视觉智能和画图都能接管。
用 Swift 原生宿主运行协议代码，不需要 Node.js，也不需要先装 Surge / Loon / Quantumult X / Stash。

当前版本：**1.0**（以仓库根目录的 [VERSION](VERSION) 为准，改这一个文件即可升级所有版本显示）。

## 快速导航

- [能做什么](#能做什么)
- [系统要求](#系统要求)
- [快速开始](#快速开始)
- [控制面板](#控制面板)
- [DeepSeek Harness 桥接](#deepseek-harness-桥接)
- [在 iPhone / iPad 上使用](#在-iphone--ipad-上使用)
- [项目结构](#项目结构)
- [卸载 / 还原](#卸载--还原)
- [开发与构建](#开发与构建)
- [常见问题](#常见问题)

## 能做什么

- **Siri 对话**：把「问千问……」交给自己的模型，支持多轮追问。
- **写作工具**：接管「撰写」，返回正文和三条修改建议。
- **视觉智能**：相机识图请求交给支持图片的模型。
- **画图**：通过支持工具调用的模型画图，图片存在本机。
- **设置页账号名**：显示模型名或余额。
- **网页控制面板**：配置服务商、API Key、模型、提示词、测试连接和聊天记录。
- **DeepSeek Harness 桥接（可选）**：所有 Siri 提问进入固定的 Harness 会话，直接用 Harness 的模型和密钥。
- **iOS 代理工具插件**：在控制面板「连接」页直接下载 Surge、Loon、Quantumult X、Stash 的插件文件。
- **界面语言**：简体中文、English、日本語、한국어，默认跟随系统。

## 系统要求

- macOS 27.3 或更新版本，且系统 Siri 已接入千问。
- 安装或卸载需要 Mac 管理员授权（系统会要求密码和／或触控 ID）。
- 自己的模型 API Key，或者一个可用的 OpenAI 兼容服务；若用 DeepSeek Harness 桥接，就让 Harness 用自己的模型配置。
- **日常使用不需要 Node.js**。`Native/bin/SiriAIUltraNative` 已经构建好（universal：arm64 + x86_64）。重新构建才需要 Xcode。

## 快速开始

### 1. 安装

在 Finder 里双击 `一键管理.command`，或在终端运行：

```bash
cd SiriAIUltra
./一键管理.command
```

按提示选 `1`。脚本会安装服务、配置 `/etc/hosts` 和本地证书信任，并自动打开控制面板。首次安装会要求输入 Mac 管理员密码。

也可以直接用命令行：

```bash
./Native/bin/SiriAIUltraNative install \
  --resources ./Core/dist
```

安装后会打开：

<https://oauth2-open.qianwen.com/gateway/oauth/banned>

也可以随时运行 `siriaiultra open`。

### 2. 配置模型

在控制面板的「模型」页：

1. 选择服务商（Grok、Claude、ChatGPT、Gemini、DeepSeek、中转或自定义服务商）。
2. 填 API Key（中转可以留空）。
3. 点「测试连接」，成功后点「保存」。

之后所有配置立即生效。密钥只保存在本机：

`/Library/Application Support/SiriAIUltra/var/store/SiriAIUltraSettings`

### 3. 确认已生效

在控制面板「概览」页看顶部状态应为「运行中」。之后可以直接用 Siri 说话，或使用系统写作工具、视觉智能和画图。

也可以从 CLI 直接写设置：

```bash
./Native/bin/SiriAIUltraNative install \
  --resources ./Core/dist \
  --provider deepseek --api-key "$DEEPSEEK_API_KEY"

# 自定义 OpenAI 兼容中转
./Native/bin/SiriAIUltraNative install \
  --resources ./Core/dist \
  --provider relay --base-url 'http://127.0.0.1:11434/v1' \
  --model qwen3 --api-key ''
```

## 控制面板

安装后打开的就是控制面板。左侧有七个页面：

| 页面 | 用途 |
| --- | --- |
| 概览 | 当前模型、状态、使用统计和最近请求。Harness 在线时，顶部会显示 `Harness / DeepSeek Harness` 和 Bridge 状态。 |
| 模型 | 配置对话模型、测试连接、画图模型和自定义服务商。 |
| 提示词 | 编辑通用、写作、视觉三套 System Prompt。 |
| 接管 | 单独开关视觉智能、写作工具、Siri 对话和设置页账号名。 |
| 聊天记录 | 查看最近 Siri 对话。Harness 模式下多轮提问归入同一个固定会话。 |
| 连接 | 查看 DeepSeek Harness 桥接状态，切换 Harness／自有模型，并下载四个 iOS 代理工具插件。 |
| 设置 | 界面语言、外观、通用设置、维护、卸载后保留设置、关于。 |

「设置」页的「关于」显示版本和运行位置（这台 Mac）；「卸载后保留设置与密钥」开关控制卸载时是否保留模型配置和密钥。默认开启，并且这份文件只在本机。

界面语言默认跟随浏览器／系统。可以在「设置」里选择简体中文、English、日本語、한국어；控制面板和 DeepSeek Harness 设置页都支持。

## DeepSeek Harness 桥接

仓库里带了一个可选的 DSH 插件：`dsh-plugin/`。它把 Siri 对话临时转给本机 DeepSeek Harness 的固定会话，不改变 Siri 的协议，也不用在 SiriAIUltra 控制面板里再填模型。

### 安装

在 DeepSeek Harness 里把本仓库的 `dsh-plugin/` 作为本地插件安装并启用。也可以在 DSH 当前会话里说：

> 请把 `<项目目录>/dsh-plugin/` 作为本地 DSH 插件安装到当前 profile 并启用。

### 使用

启用后，控制面板「连接」页会显示：

- SiriAIUltra 桥接是否在线；
- 当前固定 Harness 会话是否已建立；
- Harness 是空闲、正在回答，还是有提问排队；
- 上次错误；
- 「DeepSeek Harness」和「SiriAIUltra 自有模型」两个后端选项。

点一下即可切换，不用重启 DSH 或 SiriAIUltra。也可以从 DeepSeek Harness 的「设置 → SiriAIUltra」切换，两边读写同一个 `backend` 设置。

Harness 模式下：

- 所有 Siri 提问都进入同一个固定 DSH 会话。会话被删除或归档后，下一次提问会自动新建一个，并继续固定使用。
- 本地聊天记录也用这个固定会话号保存，不再一条消息占一个会话。
- 截图会作为图片附件送进 Harness。
- DSH 必须一直运行。Harness 等待审批或输入时，这一轮会返回 502，需要先到 Harness 处理。
- 插件停用或 DSH 退出后，会自动回退到控制面板里保存的自有模型设置。

桥接状态会写入 `~/.dsh/siriaiultra-bridge.json`（权限 600）。插件只监听本机已有的 DSH Web 服务，不开放公网端口，也不会改写 `SiriAIUltraSettings`。

## 在 iPhone / iPad 上使用

本仓库也保留了原来的四个 iOS 代理工具插件。打开控制面板的 **「连接」→「iOS 代理工具插件」**，可以直接下载对应文件：

| 代理工具 | 文件 | 直接下载 |
| --- | --- | --- |
| Surge | `Siri.LLM.sgmodule` | [下载](https://raw.githubusercontent.com/TopFlowFox/SiriAIUltra/main/%E7%AC%AC%E4%B8%89%E6%96%B9%E6%BA%90%E7%A0%81/siri-llm/Siri.LLM.sgmodule) |
| Loon | `Siri.LLM.lpx` | [下载](https://raw.githubusercontent.com/TopFlowFox/SiriAIUltra/main/%E7%AC%AC%E4%B8%89%E6%96%B9%E6%BA%90%E7%A0%81/siri-llm/Siri.LLM.lpx) |
| Quantumult X | `Siri.LLM.quanx.conf` | [下载](https://raw.githubusercontent.com/TopFlowFox/SiriAIUltra/main/%E7%AC%AC%E4%B8%89%E6%96%B9%E6%BA%90%E7%A0%81/siri-llm/Siri.LLM.quanx.conf) |
| Stash | `Siri.LLM.stoverride` | [下载](https://raw.githubusercontent.com/TopFlowFox/SiriAIUltra/main/%E7%AC%AC%E4%B8%89%E6%96%B9%E6%BA%90%E7%A0%81/siri-llm/Siri.LLM.stoverride) |

下载后把文件发到手机，在对应代理工具里导入即可。文件里的脚本地址指向本仓库的 `main` 分支，配置更新时重新导入新的模块／插件版本即可。

> 这是 iOS 上的另一条使用路径（需要代理工具的 MITM 和证书信任）。只使用 Mac 原生版时不需要安装这四个文件。

更多参数说明见 [`Core/docs/USAGE.md`](Core/docs/USAGE.md)。

## 安装改动了什么

| 位置 | 内容 | 还原 |
| --- | --- | --- |
| `/etc/hosts` | 三个千问域名的 `127.0.0.1` 映射（带标记块） | 精确恢复原文，或只删标记块 |
| 系统钥匙串 | `SiriAIUltra Local CA` 和 SSL 信任 | 按指纹／Common Name 移除 |
| `/Library/LaunchDaemons/com.neartop.siriaiultra.plist` | 后台服务 | 卸载并删除 |
| `/Library/Application Support/SiriAIUltra/` | 二进制、资源、证书、设置、日志 | 整个删除 |
| `/Library/Application Support/SiriAIUltra.settings/` | 可选的卸载后保留设置和开关 | 默认保留；关闭时不保留，`restore --purge-settings` 可全删 |
| `/usr/local/bin/siriaiultra` | CLI 启动器 | 只删除带本项目标记的文件 |

服务只监听 `127.0.0.1:443`。没有修改系统代理、VPN 或 PAC。`HostsGuard` 会在其他 App 重写 hosts 后自动补回托管块，并保留其他条目。

## 卸载 / 还原

```bash
siriaiultra restore
# 或：./一键管理.command 菜单选 2
# 彻底删除设置和密钥：
siriaiultra restore --purge-settings
```

卸载后保留的只有 `SiriAIUltraSettings`（模型、API Key、提示词等）。会话记录、图片和面板令牌不会保留。重装时如果这份设置还在，会自动恢复。

## 项目结构

```text
SiriAIUltra/
├── Native/                             macOS 原生宿主与构建好的二进制
│   ├── SiriAIUltraNative.xcodeproj/    Xcode 工程
│   ├── SiriAIUltraNative/              Swift 源码（HTTP/TLS、证书、hosts、JSCore、安装器）
│   ├── project.yml                     XcodeGen 工程描述
│   └── bin/SiriAIUltraNative           已构建的 universal Release
├── dsh-plugin/                         DeepSeek Harness 插件（Host + 设置页）
├── Core/                               SiriAIUltra 的核心 JS 源码与资源
│   ├── src/                            协议逻辑、网页控制面板源码
│   ├── dist/                           构建后的 JS（安装器使用）
│   ├── test/                           Node 测试
│   ├── Siri.LLM.*                      四个 iOS 代理工具插件
│   ├── docs/                           使用说明与开发说明
│   └── LICENSE, NOTICE                 上游与依赖的许可证
├── docs/DESIGN.md                      设计与实现说明
├── scripts/build-native.sh             构建 Release 并复制到 Native/bin
├── 一键管理.command                     交互式安装／卸载入口
├── VERSION                             全项目唯一的版本号来源
├── THIRD_PARTY_NOTICES.md
└── LICENSE
```

`Native/` 的 Swift 宿主处理网络、安全、系统集成和文件存储；`Core/` 是 SiriAIUltra 自带的核心 JS 源码和运行时，在 macOS 自带的 JavaScriptCore 中运行，负责模型调用、SSE、供应商适配和设置面板。核心源码、构建产物（`Core/dist/`）、四个手机插件和许可证都在这个仓库里，下载这一套就能安装和重新构建，不需要另外下载依赖。

## 开发与构建

### JS 控制面板与协议代码

核心代码都在 `Core/`。日常安装不需要 Node.js；只有修改 JS 源码时才需要：

```bash
cd Core
npm ci
npm test
SCRIPT_BASE='https://raw.githubusercontent.com/TopFlowFox/SiriAIUltra/main/Core/dist' \
  npm run build
```

`build.mjs` 会同时更新 `Core/dist/SiriAIUltra.*.js` 和 `Core/Siri.LLM.*`。四个 `Core/Siri.LLM.*` 文件里的脚本地址指向 `main/Core/dist/`，更新并推送后重新下载插件即可用到新版脚本。**不要手改构建产物。**

### 原生 macOS 宿主

```bash
./scripts/build-native.sh
```

它会用 `xcodebuild` 构建 Release universal 二进制并复制到 `Native/bin/SiriAIUltraNative`。也可以用 Xcode 打开 `Native/SiriAIUltraNative.xcodeproj` 后选择 `SiriAIUltraNative` scheme 运行。工程由 `Native/project.yml` 生成；新增 Swift 文件后执行 `cd Native && xcodegen generate`。

### 版本号

只改仓库根目录的 **`VERSION`**。Web 构建会把它注入控制面板的「关于」，DSH 插件会读取它显示在设置页标题，Swift 工程会通过预构建脚本生成 `GeneratedVersion.swift` 并同步 `Info.plist`。不要在各页面或源码里写死版本号。

## 常见问题

**面板显示「链接已过期」。** 点 iOS 设置里千问的「申诉与反馈」重新打开，或运行 `siriaiultra open`。

**安装后 Siri 还是原来的回答。** 确认系统 Siri 已接入千问，并确认控制面板「概览」显示「运行中」；看 `siriaiultra logs`。

**改了 hosts 又被别的 App 覆盖。** `HostsGuard` 会约两秒后补回托管块；如果另一个工具也抢写这三个域名，会打架，需要改用本地 DNS 方案。

**Harness 返回 502。** 通常是 Harness 正在等审批或提问，先到 Harness 里处理完再问。

**卸载时想连密钥一起删。** 在「设置」关闭「卸载后保留设置与密钥」，或执行 `siriaiultra restore --purge-settings`。

**真的测试过吗？** 上游 JS 测试 635 项，631 通过、4 跳过。原生安装、面板、Harness 图片转发和连接切换已在这台 Mac 上实测；详见 [docs/DESIGN.md](docs/DESIGN.md) 和源码内的测试。

## 已知边界

- 依赖 macOS 27.3 的 Siri／千问链路，系统更新可能改变主机名或请求格式。
- 本地 HTTPS 服务只实现 HTTP/1.1；`Policy` 设置在原生宿主中不起作用（请求由 URLSession 走系统网络）。
- 本地 CA 私钥在 root-only 目录。不要把 CA 私钥发给别人；不用时执行 `restore`。
- 这不是模型官方接口，也涉及改写 Siri 请求，请自行确认是否符合服务条款。
- 新系统上的 Siri 证书固定／沙盒行为仍可能变化。

## 致谢与许可

本项目使用 MIT 许可，见 [LICENSE](LICENSE)。协议代码来自上游 `siri-llm`（作者 baby），部分打包了 `@nsnanocat/util`（Apache-2.0）；原始来源与许可见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

项目：<https://github.com/TopFlowFox/SiriAIUltra>
