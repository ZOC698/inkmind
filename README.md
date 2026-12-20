# InkMind (v0.3.0)

开源跨端 PDF 手写笔记 + 无感看屏多模态 AI 伴读 + 本地优先双层长期记忆（Flutter 3.50 / Dart 3.14，支持 iPadOS / Windows / Android）。

## 核心特性

- **PDF 渲染与内容寻址书库**：基于 `pdfrx`（PDFium）。导入 PDF 时按文件内容 SHA-256 流式拷贝至 App 托管书库，跨重启/沙盒路径变动或重新导入同一文件均可无损恢复笔迹、跨页索引与对话；支持 Android SAF (`content://`) 与 iPad「文件」App。
- **压感手写层（适配 Apple Pencil）**：基于 `perfect_freehand`，全量归一化 `[0, 1]` 坐标、实时跟随双指缩放重校准；支持钢笔、荧光笔、橡皮、撤销/重做与 **仅笔书写** 防误触；每页笔迹采用防抖串行写队列与加载合并机制，避免并发丢失。
- **无感看屏 + 全文档跨页联动 AI**：自带 Gemini API Key（OS 级安全加密存储），支持学习/总结/考察/辅助修改/归档整理 5 种模式、SSE 流式输出与随时停止生成；后台逐页构建中文二元组（CJK Bigram）FTS5 索引，提问自动联动相邻页与全文档相关页。
- **双层长期记忆（项目隔离 + 全局统一）**：全平台统一内置 SQLite（`sqflite_common_ffi` + `sqlite3` 3.x），支持 `gemini-embedding-001` 向量相似度与 CJK FTS5 本地兜底检索，离线自动降级。

## 本地运行

### 1. 环境要求
- Flutter `3.50.1` / Dart `3.14.0`
- Windows 端编译需 Visual Studio 2022（勾选 **使用 C++ 的桌面开发**）
- Android 端编译需 JDK 17 与 Android SDK

### 2. 命令

```powershell
# 拉取依赖
flutter pub get

# 静态检查与自动化测试
flutter analyze
flutter test

# 运行对应平台
flutter run -d windows
flutter run -d android
```

## 三端 CI 自动构建

仓库已提交 `ios/`、`android/`、`windows/` 原生工程，并通过 `.github/workflows/build.yml` 自动执行：

1. `analyze-and-test`：`flutter analyze` + `flutter test`
2. `build-ipad-ipa`：产出未签名 `InkMind-iPad-v0.3.0.ipa`（可用 SideStore / AltStore / Sideloadly 安装到 iPad）
3. `build-windows`：产出 `InkMind-Windows-Release`
4. `build-android`：产出 `InkMind-Android-APK`（`app-release.apk`）

详细代码审阅与后续路线图见 [docs/REVIEW_AND_PLAN.md](docs/REVIEW_AND_PLAN.md)。
