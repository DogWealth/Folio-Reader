# 知页 Folio Reader

Windows 与 macOS 桌面 PDF 阅读器，支持划词翻译、AI 助读和本地知识库。阅读时可以把选文、疑问或一段对话存成笔记，复习时从笔记跳回原文。

## 快速开始

### Windows

使用 Windows 10 或 11 x64、Microsoft Edge WebView2 Runtime、.NET Framework 4.8、Node.js 22（含 npm）、PowerShell 和 curl。构建脚本使用 Windows 自带的 .NET Framework C# 编译器。

```powershell
git clone https://github.com/DogWealth/Folio-Reader.git
Set-Location Folio-Reader
.\prepare.ps1
& ".\dist\知页 Folio.exe"
```

首次构建会按锁文件安装 npm 依赖，下载 WebView2 SDK 并校验 SHA-256。若无法连接 NuGet，可将从 [NuGet 下载的 WebView2 SDK 1.0.4370.26](https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/1.0.4370.26/microsoft.web.webview2.1.0.4370.26.nupkg) 保存为仓库根目录的 `webview.zip` 后重试，脚本仍会校验文件。将程序移到其他目录时，请保留可执行文件和同级的 `Folio` 目录。日常运行无需 Node.js。

### macOS

使用 macOS 14 及以上版本（支持 Apple Silicon 与 Intel）和 Xcode Command Line Tools（`xcode-select --install`）。无需预先全局安装 Node.js 或 Homebrew：若本机未安装 Node.js 20+，`prepare.sh` 会自动下载官方 Node.js 22 LTS 便携包至已忽略的 `sdk/node/` 目录并校验 SHA-256，使用系统自带 `swiftc` 编译生成原生 `WKWebView` 应用包。

```bash
git clone https://github.com/DogWealth/Folio-Reader.git
cd Folio-Reader
./prepare.sh
open "dist/知页 Folio.app"
```

可将 `dist/知页 Folio.app` 拖入「应用程序」目录，或通过访达「打开方式」打开 PDF。日常运行无需 Node.js。

启动后点击「打开 PDF」（macOS 支持 `⌘ O`），选择本机文档。仓库不包含教材。若要在启动时加载 2027 年 CFA 一级教材，可在启动进程前设置环境变量 `FOLIO_CFA_DIR`（Windows: `$env:FOLIO_CFA_DIR`，macOS: `FOLIO_CFA_DIR=/path/to/cfa "dist/知页 Folio.app/Contents/MacOS/Folio"`）为教材目录。程序只扫描该目录的顶层 PDF，根据文件名中的 `L1V1` 至 `L1V10` 识别卷号。

## 阅读与笔记

- 阅读时可搜索、添加书签、切换六种主题和调整亮度。有文字层的 PDF 支持划词，扫描件需要先做 OCR。
- 翻译和助读可独立配置。默认翻译使用 Google 网页翻译接口，默认助读使用本机登录的 Codex CLI。也可接入兼容 OpenAI Chat Completions 的服务。
- 选择「AI 笔记」生成草稿，或用「写笔记」离线记录。从「我的疑问」跟踪进度，通过「查看原文」回到选文。
- 知识库支持多维筛选、Markdown 和数学公式、回收站及单条笔记导出。详见[使用说明](GUIDE.md)。

## 数据与隐私

本地阅读无需登录。知识库位于：
- Windows：`%LOCALAPPDATA%\ZhiyeFolio\knowledge.sqlite3`
- macOS：`~/Library/Application Support/ZhiyeFolio/knowledge.sqlite3`

请在关闭所有知页窗口后备份该文件，Windows 与 macOS 的数据库格式完全兼容。笔记和阅读记录未单独加密；API 密钥在 Windows 上由当前用户凭据（DPAPI）加密保存，在 macOS 上保存于系统钥匙串（Keychain）。

在线翻译会向所选服务发送选文。AI 功能会根据操作发送问题、引用的文字、相关对话或笔记内容。外部服务可能限流或收费。处理保密材料时，请关闭自动翻译并避免使用云端功能。

## 开发

- Windows：首次构建后，运行 `.\build.ps1 -Quick` 仅更新前端；修改 C# 后，先关闭程序再运行 `.\build.ps1`。
- macOS：首次构建后，运行 `./build.sh --quick` 仅更新前端；修改 Swift 后，先关闭程序再运行 `./build.sh`。

| 文件 | 职责 |
| --- | --- |
| `Folio.cs` | Windows 桌面宿主、PDF 访问、翻译与 AI 接口 |
| `KnowledgeStore.cs` | 基于 Windows SQLite 的笔记存储 |
| `macos/*.swift`、`prepare.sh`、`build.sh` | macOS 原生 AppKit/WKWebView 宿主、Keychain、SQLite 与打包脚本 |
| `main.js`、`index.html`、`style.css` | 书架、PDF 阅读、助读和设置 |
| `knowledge.js` | 知识库、疑问管理、选文定位 |
| `answer.js`、`terms.js`、`art.js` | Markdown 与公式排版、术语、图标 |

项目使用 [MIT 许可证](LICENSE)。第三方依赖的许可证随构建产物存放在 `dist\Folio\licenses`（Windows）或 `dist/知页 Folio.app/Contents/Resources/licenses`（macOS）。
