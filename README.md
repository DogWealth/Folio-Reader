# 知页 Folio Reader

一款轻量、本地优先的 Windows 与 macOS 桌面 PDF 阅读器，集成了划词翻译、AI 助读和本地知识库。阅读时可以把选文、疑问或一段对话存成笔记，复习时从笔记跳回原文。

最初写这个工具，只是为了解决自己读几百页英文教材或技术文档时遇到的一些小困扰：查词要切翻译软件、问公式要复制进浏览器、记下来的笔记过两周就忘了出自哪一页。于是干脆把基础 PDF 阅读、划词翻译、上下文 AI 助读和本地 SQLite 知识库整合进一个克制的桌面应用里，不依赖账号登录，也尽量控制体积和依赖。

目前已支持 **Windows（C# / WebView2）** 与 **macOS 14+（原生 Swift / `WKWebView`）** 双端运行，macOS 完整应用包大约 **7.1 MB**。更详细的操作细节也可以参考 [使用说明（GUIDE.md）](GUIDE.md)。

![知页 Folio 深色模式主界面：左侧目录树定位至第 6 章正态分布，中间为 OpenStax《Introductory Business Statistics》第 288 页，右侧为 AI 助读与 KaTeX 公式排版](./docs/images/01-hero-reading-ai.png)
*▲ 主界面示例（使用采用 CC BY 4.0 协议的 OpenStax 英文教材《Introductory Business Statistics》第 288 页）：左侧目录定位到当前小节，中间渲染正文与图 6.2，右侧 AI 助读支持 Markdown 与 KaTeX 数学公式显示。*

---

## 设计取舍与核心特性

- **尽量保持轻量与原生**：没有使用 Electron。Windows 版基于系统自带的 .NET Framework 4.8 C# 编译器与 Edge WebView2 宿主；macOS 版直接用系统 `swiftc` 编译原生 AppKit + `WKWebView` 宿主，原生支持 Apple Silicon 与 Intel，整包体积约 7.1 MB（主可执行文件不到 400 KB）。
- **把常用阅读动作放在选区附近**：在带文字层的 PDF 中拖选文字，可以直接触发翻译、问 AI、生成或手写笔记、记疑问、摘录和复制，减少在多个窗口之间来回切换的打断感。
- **翻译与 AI 助读独立配置**：默认翻译使用免密钥的 Google 网页翻译接口，默认助读调用本机已登录的 Codex CLI；两者都支持分别接入兼容 OpenAI Chat Completions 的云端或本机服务（如 `localhost` 上的本地模型）。如果用于 2027 年 CFA 一级教材，也内置了一张本地金融术语表作为离线补充。
- **支持 Markdown 与数学公式排版**：AI 回答和知识库笔记均接入 KaTeX，对 `$...$`、`$$...$$`、`\(...\)`、`\[...\]` 做了先保护再解析的处理，长公式会自动适度缩放以减少截断。
- **笔记与原文位置保持关联**：每条从选文创建的笔记会记录 PDF 指纹、页码、章节与页内相对坐标，复习时点击「查看原文」可以跳回对应页面并标出原选区。
- **本地优先，不强制登录**：日常阅读、全文检索、目录、书签和知识库全部在本地运行。笔记保存在单一 SQLite 文件（`knowledge.sqlite3`）中，Windows 与 macOS 数据格式完全兼容；API 密钥交给系统安全存储（macOS 钥匙串 / Windows DPAPI）保管。

---

## 功能演示（以 631 页开源英文教材为例）

下面以 Rice University OpenStax 发布的开源英文教材 **`Introductory Business Statistics`**（631 页，CC BY 4.0 协议）作为示例文档，按日常阅读流程介绍主要功能。

### 1. 书架与知识空间

启动后默认进入书架视图。左侧栏上半部分管理**全部文档、最近阅读、我的收藏、阅读摘录**，下半部分衔接**知识库、我的疑问、按已有笔记自动汇总的领域**以及文件夹和最近打开记录。主区域支持列表/网格视图切换、排序与 `⌘/Ctrl + K` 检索，右上角保留最近文档的「继续阅读」入口。从书架移除条目只会移除列表入口，不会删除磁盘上的原文件。

![书架与资料库界面：展示文档名称、页数、阅读进度、收藏标记、右上角继续阅读入口及左侧知识空间统计](./docs/images/02-shelf-library.png)
*▲ 书架视图：右侧显示当前文档页数、进度条与继续阅读按钮，左侧「知识空间」汇总知识库条目数与尚未掌握的疑问数。*

### 2. 划词操作条与选词翻译

在有文字层的 PDF 中双击单词或拖选句子（单次上限 8000 字符），选区旁会弹出包含 **翻译、问 AI、AI 笔记、写笔记、记疑问、摘录、复制** 的操作条。翻译支持 8 种目标语言，本次运行中已请求的译文会自动缓存；顶部工具栏提供「自动翻译」开关（开启前会有确认提示）。扫描版 PDF 若没有文字层，需要先做 OCR。

![划词操作条与翻译弹窗：在第 85 页选中几何平均数相关段落，展示 8 项快捷按钮及默认 Google 翻译结果](./docs/images/03-selection-translate.png)
*▲ 第 85 页划词翻译示例：默认使用免密钥 Google 网页翻译接口，也可在设置中切换为本机 Codex 或自定义 OpenAI 兼容接口。*

### 3. 全文检索与书签

按 `⌘/Ctrl + F` 打开左侧搜索栏并输入关键词，程序会分批扫描整本 PDF 并列出匹配页数与上下文片段。点击结果跳转后，页面内命中的词条会通过浏览器原生 CSS Custom Highlight API 高亮显示，不影响正常划词与复制。需要标记重点页面时，可按 `⌘/Ctrl + D` 添加或移除书签。

![全文检索与页内高亮：在 631 页文档中搜索 normal distribution 命中 104 页，跳转第 288 页后高亮展示匹配词条](./docs/images/04-search-highlight.png)
*▲ 跨 631 页检索 `normal distribution`：左侧按页列出上下文摘要，右侧页面内自动高亮命中词条，顶部书签图标同步标示已收藏状态。*

### 4. 六种阅读主题、强调色与独立亮度调节

点击右上角太阳图标可打开即时生效的「外观与亮度」浮层，支持在**深色、纯黑、浅色、暖纸、护眼绿、跟随系统**之间切换，选择五种强调色（中性、蓝色、青绿、紫色、琥珀），或将知页界面亮度在 **30%–115%** 之间独立调节（不改变系统屏幕亮度）。查看照片或彩色图表时，取消勾选「PDF 页面跟随主题」即可保留 PDF 原色。

![暖纸主题与外观亮度快捷面板：第 290 页图 6.4 展示阴影面积概率，右上角展开 6 主题、5 强调色与亮度滑块](./docs/images/05-theme-paper-appearance.png)
*▲ 暖纸主题配合琥珀强调色阅读第 290 页，右上角浮层内的所有外观选项均实时生效并自动保存。*

### 5. 上下文 AI 助读

点击右上角「AI 助读」（或划词后点「问 AI」），右侧会展开助读侧栏。默认附带当前页文字（上限 16000 字符）或所选原文片段，点击输入框上方的引用标签可随时取消引用；最多保留最近 6 条对话作为上下文。每条回答下方可直接点「**保存笔记**」（直接复用已有回答，不再发起 AI 请求）或「**记疑问**」，顶部「**整理对话**」可将多轮讨论提炼成结构化草稿，左下角可快速切换当前服务下的可用模型。

### 6. 本书笔记侧栏与原文坐标回跳

在阅读页左侧切到「笔记」标签，可以集中查看当前文档关联的所有笔记，也提供「写笔记」「记疑问」「AI 总结本页」（仅提取当前页文字）和「打开知识库」入口。每条选文笔记记录页内归一化矩形坐标（不受窗口缩放或 DPI 变化影响），点击「**查看原文 ↗**」会跳到对应页、高亮原选区，并在页面右侧边缘挂载笔记/疑问锚点图标，点击图标即可直接在浮窗内查看或编辑。

![护眼绿主题下的本书笔记面板与原文锚点：从知识库跳回第 288 页，高亮原选文并在页边显示笔记图标](./docs/images/06-margin-notes-jump.png)
*▲ 护眼绿主题配合青绿强调色：点击「查看原文」后自动定位到第 288 页原句并显示右侧页边锚点，左侧面板置顶当前页关联笔记。*

### 7. 本地 SQLite 知识库与「我的疑问」

知识库提供**概念笔记、疑问笔记、章节总结、公式笔记、个人思考**五种类型，支持按领域、项目、类型/状态、主题和来源五维组合筛选，以及多关键词全文搜索（穿透标题、正文、我的理解、原文出处与相关对话）。

「我的疑问」支持 **`待解决 → 理解中 → 已理解 → 已掌握`** 四阶段跟踪，侧栏角标只统计尚未掌握的条目；在疑问详情页底部可直接继续追问 AI，首次追问成功后状态会自动转为「理解中」，追问历史归档在「相关对话」折叠区。单条笔记支持导出 Markdown，移除的条目可从「回收站」恢复。

![本地 SQLite 知识库双栏界面：展示五维筛选器、四类笔记卡片、KaTeX 公式、独立我的理解与原文出处回跳按钮](./docs/images/07-knowledge-base.png)
*▲ 知识库视图：右侧详情清晰区分 AI 整理内容、「我的理解」与「原文出处」，点击「查看原文 ↗」即可回到 PDF 原句。*

### 8. 笔记编辑器：实时预览与独立的「我的理解」

编辑器支持 Markdown 与数学公式实时预览（`⌘/Ctrl + Enter` 快速保存）。若笔记已有正文，触发「AI 整理」后会先以草稿形式展示，需手动点击「采用草稿」才会替换；下方的「**我的理解**」明确标示「仅自己编辑，不发送给 AI」，整理与追问都不会读取或改写这一栏。

![笔记编辑器弹窗：上方为 KaTeX 实时预览与 AI 整理，下方为不发给 AI 的我的理解区，右侧为分类元数据与原文出处](./docs/images/08-note-editor-preview.png)
*▲ 笔记编辑器：在保留 AI 辅助整理的同时，将个人理解独立隔离在本地编辑区。*

---

## 快捷键速查

> macOS 上可使用 `⌘` 代替 `Ctrl`（`Ctrl` 同样可用）。

| 操作 | 快捷键 |
| --- | --- |
| 打开本地 PDF（macOS 原生菜单） | `⌘ + O` |
| 搜索书架、知识库或当前文档 | `⌘ / Ctrl + F` 或 `⌘ / Ctrl + K` |
| 添加或取消当前页书签 | `⌘ / Ctrl + D` |
| 上一页 / 下一页 | `←` / `→` 或 `Page Up` / `Page Down` |
| 首页 / 末页 | `Home` / `End` |
| 放大 / 缩小 | `Ctrl + 滚轮` 或 `⌘ / Ctrl + +` / `-` |
| AI 助读发送问题 / 换行 | `Enter` / `Shift + Enter` |
| 保存笔记编辑器 | `⌘ / Ctrl + Enter` |
| 收起弹窗、助读栏或左侧栏 | `Esc` |

---

## 快速开始

构建完成后，**日常运行无需 Node.js**。

### macOS

使用 macOS 14 及以上版本（支持 Apple Silicon 与 Intel）和 Xcode Command Line Tools（`xcode-select --install`）。无需预先全局安装 Node.js 或 Homebrew：若本机未安装 Node.js 20+，`prepare.sh` 会自动下载官方 Node.js 22 LTS 便携包至已忽略的 `sdk/node/` 目录并校验 SHA-256，使用系统自带 `swiftc` 编译生成原生 `WKWebView` 应用包。

```bash
git clone https://github.com/DogWealth/Folio-Reader.git
cd Folio-Reader
./prepare.sh
open "dist/知页 Folio.app"
```

可将 `dist/知页 Folio.app` 拖入「应用程序」目录，或通过访达「打开方式」打开 PDF。

### Windows

使用 Windows 10 或 11 x64、Microsoft Edge WebView2 Runtime、.NET Framework 4.8、Node.js 22（含 npm）、PowerShell 和 curl。构建脚本使用 Windows 自带的 .NET Framework C# 编译器。

```powershell
git clone https://github.com/DogWealth/Folio-Reader.git
Set-Location Folio-Reader
.\prepare.ps1
& ".\dist\知页 Folio.exe"
```

首次构建会按锁文件安装 npm 依赖，下载 WebView2 SDK 并校验 SHA-256。若无法连接 NuGet，可将从 [NuGet 下载的 WebView2 SDK 1.0.4370.26](https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/1.0.4370.26/microsoft.web.webview2.1.0.4370.26.nupkg) 保存为仓库根目录的 `webview.zip` 后重试，脚本仍会校验文件。将程序移到其他目录时，请保留可执行文件和同级的 `Folio` 目录。

### 打开文档与 CFA 教材目录（可选）

启动后点击「打开 PDF」（macOS 支持 `⌘ + O`），选择本机文档。仓库不包含任何教材。若要在启动时自动挂载 2027 年 CFA 一级教材，可在启动进程前设置环境变量 `FOLIO_CFA_DIR` 为教材目录：

- macOS：`FOLIO_CFA_DIR=/path/to/cfa "dist/知页 Folio.app/Contents/MacOS/Folio"`
- Windows：`$env:FOLIO_CFA_DIR="C:\path\to\cfa"; & ".\dist\知页 Folio.exe"`

程序只扫描该目录的顶层 PDF，根据文件名中的 `L1V1` 至 `L1V10` 识别卷号，并在简体中文翻译时支持优先匹配本地 CFA 金融术语表。更多功能说明见 [使用说明（GUIDE.md）](GUIDE.md)。

---

## 数据与隐私

本地阅读无需登录。知识库位于：

- **macOS**：`~/Library/Application Support/ZhiyeFolio/knowledge.sqlite3`
- **Windows**：`%LOCALAPPDATA%\ZhiyeFolio\knowledge.sqlite3`

请在关闭所有知页窗口后备份该文件，Windows 与 macOS 的数据库格式完全兼容。如果原 PDF 移动了位置，先用「打开 PDF」重新打开同一份文件即可恢复原文定位。

笔记和阅读记录未单独加密；API 密钥在 Windows 上由当前用户凭据（DPAPI）加密保存，在 macOS 上保存于系统钥匙串（Keychain）。在线翻译会向所选服务发送选文，AI 功能会根据操作发送问题、引用的文字、相关对话或笔记内容（不含「我的理解」）。外部服务可能限流或收费。处理保密材料时，请关闭自动翻译并避免使用云端功能，或改用本机部署的兼容接口。

---

## 开发与项目结构

- **macOS**：首次构建后，运行 `./build.sh --quick` 仅更新前端；修改 Swift 后，先关闭程序再运行 `./build.sh`。
- **Windows**：首次构建后，运行 `.\build.ps1 -Quick` 仅更新前端；修改 C# 后，先关闭程序再运行 `.\build.ps1`。

| 文件 | 职责 |
| --- | --- |
| `Folio.cs` | Windows 桌面宿主、PDF 访问、翻译与 AI 接口 |
| `KnowledgeStore.cs` | 基于 Windows SQLite 的笔记存储 |
| `macos/*.swift`、`prepare.sh`、`build.sh` | macOS 原生 AppKit/WKWebView 宿主、Keychain、SQLite 与打包脚本 |
| `main.js`、`index.html`、`style.css` | 书架、PDF 阅读、助读和设置 |
| `knowledge.js` | 知识库、疑问管理、选文定位 |
| `answer.js`、`terms.js`、`art.js` | Markdown 与公式排版、术语、图标 |

---

## 许可证、示例教材署名与反馈

项目使用 [MIT 许可证](LICENSE)。第三方依赖的许可证随构建产物存放在 `dist\Folio\licenses`（Windows）或 `dist/知页 Folio.app/Contents/Resources/licenses`（macOS）。

项目仍在持续打磨中，无论是排版细节、PDF 兼容性还是多平台体验，难免还有不足之处。欢迎试用并通过 Issue 或 PR 提出问题与改进建议。

### 示例截图所用开源教材署名

本 README 所有界面截图中的英文教材页面节选自 Rice University OpenStax 发布的开源教材：

- **书名**：*Introductory Business Statistics*
- **主要作者**：Alexander Holmes（The University of Oklahoma）、Barbara Illowsky（De Anza College）、Susan Dean（De Anza College）
- **发布机构**：OpenStax, Rice University（© 2018 Rice University）
- **许可协议**：[Creative Commons Attribution 4.0 International License (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/)
- **免费获取**：Download for free at https://openstax.org/details/books/introductory-business-statistics.
