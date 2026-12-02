# InkMind (MVP v0.1)

开源跨端 PDF 手写笔记 + 多模态 AI 伴读 + 本地优先长期记忆（Flutter）。

## 已实现的 MVP 核心功能

- **PDF 渲染与文本提取**：基于 `pdfrx`（PDFium），支持 Windows / Android / iPadOS。
- **非破坏性压感手写层**：基于 `perfect_freehand`，归一化 `[0, 1]` 坐标存储（换设备/缩放不偏移），支持钢笔、防遮挡荧光笔（`BlendMode.multiply`）、橡皮、撤销，以及 **仅手写笔防误触模式**（适配 iPad Apple Pencil）。
- **多模态 Gemini 伴读**：支持自带 API Key（BYOK）、SSE 流式输出，提问时可一键附带 **当前页提取文本 + 当前页手写合成截图**。
- **本地长期记忆（Hybrid RAG）**：SQLite 本地持久化 + `gemini-embedding-001`（768 维）向量相似度检索 + SQLite FTS5 全文检索兜底，自动沉淀每次问答并支持一键将当前页写入记忆库。

## 在 Windows 笔记本上快速运行

### 1. 环境准备
1. 安装 [Flutter SDK](https://docs.flutter.dev/get-started/install/windows/desktop)（建议 Flutter 3.50+ / Dart 3.14+）。
2. 安装 Visual Studio 2022（勾选 **使用 C++ 的桌面开发**，编译 Windows 端及 `pdfrx` 原生库必需）。
3. 如需真机调试 Android，安装 Android Studio 与 Android SDK，手机开启 USB 调试。

### 2. 初始化原生平台目录并运行
解压本项目后，在 `inkmind` 根目录打开 PowerShell：

```powershell
# 生成 windows / android / ios 原生工程目录（不会覆盖已有的 lib/ 与 pubspec.yaml）
flutter create --platforms=windows,android,ios .

# 拉取依赖
flutter pub get

# 在 Windows 笔记本上直接运行
flutter run -d windows

# 连接 Android 手机后运行
flutter run -d android
```

### 3. 在没有 Mac 的情况下给 iPad 打包
本项目已内置 `.github/workflows/build.yml`：
1. 将代码推送到你的 GitHub 仓库。
2. 在 GitHub Actions 中触发 `Build Multi-Platform` 工作流，会自动使用免费的 macOS Runner 编译出未签名 IPA（`InkMind-iPad-unsigned.ipa`）。
3. 下载后可通过 **AltStore / SideStore**（免费 Apple ID 即可）安装到 iPad 上测试 Apple Pencil 手写体验。

## 后续迭代建议（v0.2+）
- 批量后台索引整本 PDF 到长期记忆库
- 套索选中手写内容直接“问 AI”
- 本地 Ollama / OpenAI 兼容接口切换
- WebDAV / Git 同步本地 SQLite 与 PDF 库
