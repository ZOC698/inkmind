# InkMind 代码审阅报告与迭代计划书

- 审阅对象：`E:\inkmind`（`main` @ `9dd4fe1`，共 12 个 Dart 文件，约 3,500 行）
- 审阅日期：2026-12-02
- 审阅方式：逐文件人工通读。本机**未安装 Flutter SDK**，因此本报告中的结论均来自静态审阅，尚未在真机或 CI 上运行验证（标注「待验证」的需要实测确认）。

---

## 1. 总体评价

架构骨架是对的，值得延续：

- **逐页叠加层**：通过 `pdfrx` 的 `pageOverlaysBuilder` 给每页挂一个 `InkOverlay`，笔迹天然跟随页面滚动/缩放，这是比「整屏一张透明画布」正确得多的做法。
- **归一化坐标 + 统一图层模型**（`PageLayer` vector / rasterBlock / aiOverlay）为后续绘画和 AI 写回留好了扩展位。
- **服务分层清晰**：`DatabaseService` / `MemoryService` / `GeminiService` / UI 解耦，便于替换底层。

但交接文档对完成度的描述**偏乐观**。审阅发现若干会直接影响「能不能用」的问题：Android 修好编译后很可能启动即崩溃、缩放后笔迹错位、笔迹保存存在竞态、iPad 上重新打开 PDF 可能丢笔记、中文检索基本失效。这些应在继续加新功能之前优先解决。

---

## 2. 审阅发现

### 2.1 严重（会导致崩溃、数据丢失或核心功能不可用）

| # | 问题 | 位置 | 说明 | 修复方向 |
|---|---|---|---|---|
| C1 | **Android 启动大概率崩溃**（待验证） | [database_service.dart](file:///E:/inkmind/lib/services/database_service.dart#L89-L119) | Android 端 `sqflite` 使用系统自带 SQLite，系统 SQLite 通常只编译了 FTS3/FTS4，**没有 FTS5**（Room 也因此只支持 FTS4）。`onCreate` 中 `CREATE VIRTUAL TABLE ... USING fts5` 会抛 `no such module: fts5`，数据库初始化失败，`main()` 中 `await init()` 直接崩溃。也就是说，**只修 `file_picker` 让 CI 变绿，得到的 APK 很可能打不开**。 | 全平台统一改用自带 SQLite 的方案：`sqlite3` 3.x（`sqlite3_flutter_libs` 已 EOL，官方提示改用 `sqlite3` 3.x）+ `sqflite_common_ffi`，或迁移到 `drift`。这样 FTS5 / trigram 在所有平台都可用，行为一致。 |
| C2 | **缩放后笔迹错位** | [ink_overlay.dart](file:///E:/inkmind/lib/widgets/ink_overlay.dart#L190-L211) | 手势识别器只在首次构建时创建，回调闭包捕获的是**当时**的 `pageSize`；`GestureRecognizerFactoryWithHandlers` 的 initializer 是空的。之后双指缩放页面变大/变小，识别器仍用旧尺寸归一化，**新写的字会偏移**。iPad 上「笔写字 + 手指缩放」正是最常见场景。 | 事件发生时实时取尺寸（`context.size` / `RenderBox`），或在 initializer 中刷新回调与 `stylusOnlyMode`。补一个「缩放后书写」的 Widget 测试。 |
| C3 | **笔迹保存存在竞态，可能丢笔迹** | [workspace_screen.dart](file:///E:/inkmind/lib/screens/workspace_screen.dart#L217-L244)、[database_service.dart](file:///E:/inkmind/lib/services/database_service.dart#L303-L337) | ① 每一笔都会「读出整页 JSON → 修改 → 整页写回」，且调用方不 `await`；连续快速书写时多个写入并发，可能**旧状态后写入、覆盖新状态**。② `_ensurePageStrokesLoaded` 加载还没完成时，如果用户已经落笔，这一笔会把数据库里的旧笔迹整页覆盖掉；随后加载结果回来，又把内存里的新笔覆盖。③ `pageOverlaysBuilder` 每次 build 都会触发加载，同一页可能并发查询很多次。 | 每页一个串行写队列 + 防抖（如 300ms）合并写入；页面「加载中」状态下先缓冲笔迹，加载完成后再合并；加载请求去重。 |
| C4 | **iPad 上重新打开同一 PDF 可能丢笔记** | [workspace_screen.dart](file:///E:/inkmind/lib/screens/workspace_screen.dart#L138-L166) | 文档身份用的是**绝对文件路径**（`file_path UNIQUE`）。iOS 上 `file_picker` 返回的是复制到临时目录的副本，临时目录会被系统清理；而且 App 更新/重装后沙盒路径中的 UUID 会变化。结果是：存储的路径失效，或者同一本书被识别为新文档，**原来的笔迹和对话「消失」**。另外，`documents` 表里有最近文档，但界面上没有入口可以重新打开。 | 导入时把 PDF 复制进 App 自己的资料库目录；用**文件内容 SHA-256** 作为文档 ID；数据库只存相对路径；增加「最近文档 / 书架」入口。 |
| C5 | Android CI 编译失败（交接文档中的已知问题） | [pubspec.yaml](file:///E:/inkmind/pubspec.yaml#L19) | `file_picker: ^8.1.4` 与 Flutter 3.50 要求的 `compileSdk >= 36` 冲突。已在 pub.dev 确认最新版为 `13.4.1`（2026-11-21 发布）。 | 升级到 `^13.4.1`。这是大版本跨越（8 → 13），需要核对 API 是否有变化。 |

### 2.2 高优先级

| # | 问题 | 位置 | 说明 | 修复方向 |
|---|---|---|---|---|
| H1 | **中文检索基本失效**（跨页联动、记忆兜底都受影响） | [database_service.dart](file:///E:/inkmind/lib/services/database_service.dart#L588-L597) | FTS5 `unicode61` 分词器会把连续的中文字符整段当成**一个词**；`_extractSearchTokens` 又按空格切分查询，「这个定理怎么证明」只会得到一个完整长串，FTS 匹配不到，LIKE 兜底也几乎匹配不到。现有测试全部是英文，所以没有暴露这个问题。 | 方案 A：使用自带 SQLite（见 C1）后改用 `trigram` 分词器；方案 B：在 Dart 侧把中文切成二元组（bigram）后写入 FTS。补中文测试用例。 |
| H2 | **错误提示被当成长期记忆存储** | [ai_sidebar.dart](file:///E:/inkmind/lib/widgets/ai_sidebar.dart#L214-L226) | 只排除了以「请求失败」开头的回复；未配置 API Key 时的提示语「请先点击右上角设置…」、「未收到模型回复」等都会被写入项目记忆。此外，每一轮问答都会自动入库，时间一长记忆库会被大量低价值内容淹没。 | 只在成功完成时保存；把自动保存改为可配置；实现交接文档 P1 中的「记忆巩固」（定期压缩合并）。 |
| H3 | **断网时 AI 整体不可用，且无法取消** | [gemini_service.dart](file:///E:/inkmind/lib/services/gemini_service.dart#L61-L94) | `embedText` 没有捕获网络异常、没有超时，断网时抛出的异常会让整个提问失败（而不是降级到 FTS 检索）。流式回复没有「停止」按钮，也没有超时。`saveMemoryEntry` 调用不 `await`，异常无人处理。 | 加 try/catch + 超时，embedding 失败时降级为 FTS；为流式请求加取消按钮。 |
| H4 | **书写性能隐患**（页面笔迹多时会卡） | [ink_overlay.dart](file:///E:/inkmind/lib/widgets/ink_overlay.dart#L258-L262)、[ink_overlay.dart](file:///E:/inkmind/lib/widgets/ink_overlay.dart#L343-L359) | ① 每画完一笔，静态层会对**整页所有笔迹**重新跑一遍 `getStroke` 并重建 Path，没有缓存；② 书写中每个移动事件都复制整个点数组（复杂度 O(n²)）。笔迹少时看不出来，写满一页公式后会明显掉帧，与「低配设备流畅」的目标相悖。 | 按笔迹 ID 缓存 Path；把已完成的笔迹缓存为 `ui.Picture`，新增一笔时增量绘制；书写中改用可变的点缓冲区。 |
| H5 | **AI 看屏截图不精确、体积大** | [workspace_screen.dart](file:///E:/inkmind/lib/screens/workspace_screen.dart#L270-L281) | 截取的是整个阅读器视口（包括页间空白和相邻页的局部），以 1.5 倍分辨率 PNG 格式 base64 编码上传。在 iPad Pro 上一张约 2000×1500 的 PNG 可能有数 MB，每次提问都上传，又慢又费流量。 | 用 `pdfrx` 离屏渲染当前页，再合成该页笔迹，得到「精确的单页图」；使用 JPEG/WebP，长边限制在约 1600px。 |
| H6 | API Key 明文存储 | [gemini_service.dart](file:///E:/inkmind/lib/services/gemini_service.dart#L34-L58) | 存放在 `SharedPreferences` 中（Windows 上是明文 JSON 文件）。 | 改用 `flutter_secure_storage`（11.2.0）。 |
| H7 | **CI 与原生工程不可复现** | [build.yml](file:///E:/inkmind/.github/workflows/build.yml) | 仓库没有提交 `ios/`、`android/`、`windows/` 原生目录，每次 CI 都临时运行 `flutter create`：Android 和 Windows 的包名默认是 `com.example.inkmind`；Info.plist 的配置每次都靠脚本注入；Flutter 版本使用 `channel: stable`，没有固定，哪天 stable 升级就可能突然构建失败；CI 中也没有运行 analyze 和 test。 | 生成并提交三端原生目录（统一包名 `com.inkmind.app`）；在 CI 中固定 `flutter-version: 3.50.1`；新增一个先跑 analyze + test 的 job。 |

### 2.3 中优先级

| # | 问题 | 说明 |
|---|---|---|
| M1 | 向量检索效率低 | 每次提问都会把该作用域下**全部**记忆片段读出，并对 embedding 做 JSON 解析后再算余弦相似度。embedding 以 JSON 文本形式存储，体积约为 Float32 BLOB 的 3 倍。建议：改存 BLOB 并在内存中缓存；embedding 请求区分 `RETRIEVAL_DOCUMENT` / `RETRIEVAL_QUERY` 任务类型；索引时使用批量接口，而不是逐条请求。 |
| M2 | 项目记忆隔离不彻底 | 把文档切换到另一个项目后，该文档之前写入的记忆仍然留在原项目下。`_createProjectDialog` 新建项目时，还会**静默地**把当前文档移到新项目。 |
| M3 | 没有数据库迁移机制 | `openDatabase(version: 2)` 没有 `onUpgrade`。现在改表结构还来得及，一旦用户在真机上积累了笔记，再改就有丢数据的风险。应在 Phase 1 建立迁移框架。 |
| M4 | 缺少基础导航 | 没有书架/最近文档、页面缩略图、页码跳转和文档内搜索的界面。 |
| M5 | AI 回复按纯文本显示 | 模型输出的 Markdown 和 LaTeX 公式以原文显示。对数学学习场景来说，这是影响很大的体验短板。可选 `gpt_markdown`（1.4.1，内置 LaTeX）或 `flutter_markdown_plus` + 公式渲染。 |
| M6 | 橡皮擦与撤销能力弱 | 橡皮擦只检测「点」与擦除位置的距离，快速划过的笔迹点间距较大，可能擦不到（应检测线段距离）；只能整笔删除，不支持局部擦除；没有重做（redo）。 |
| M7 | 防误触只在 iOS 默认开启 | Windows（Surface）和 Android（S Pen）用户默认没有「仅笔书写」。应在检测到触控笔后自动开启。 |
| M8 | 模型配置写死 | `gemini-2.5-flash` 在 3 处硬编码。应集中到配置中，为 P1 的多模型切换（Ollama / OpenAI 兼容接口）做准备。 |
| M9 | 「防遮挡荧光笔」实际未实现 | `BlendMode.multiply` 是在独立的 RepaintBoundary 图层内与透明背景相乘，等同于普通半透明叠加，并不会与下方的 PDF 文字做正片叠底。另外，代码注释提到的压感「gamma 曲线」也没有实现。 |

### 2.4 低优先级

- 版本号不一致：`pubspec.yaml` 中是 `0.2.0+1`，README 写的是 v0.1，交接文档写的是 v0.2.1；README 中引用的工作流名称和 IPA 文件名也与 `build.yml` 不一致。
- 6 条 `material_ui` 迁移提示（交接文档中已知）。
- 窄屏下 AI 面板以底部弹窗打开时，传入的页码等参数是打开那一刻的快照，翻页后不会更新。
- 测试覆盖不足：4 个测试只覆盖了「理想路径」，没有覆盖中文检索、向量检索路径、缩放后书写、保存并发等场景。

---

## 3. 迭代计划

```mermaid
flowchart LR
    P0["Phase 0 环境与基线"] --> P1["Phase 1 稳定性与数据安全"]
    P1 --> P2["Phase 2 手写体验"]
    P1 --> P3["Phase 3 AI 质量"]
    P2 --> P4["Phase 4 书库与授信源"]
    P3 --> P4
    P4 --> P5["Phase 5 同页绘画引擎"]
```

### Phase 0：环境与基线（约 0.5–1 天）

目标：建立可复现的构建环境，三端 CI 全部通过。

1. 本机环境：安装 Flutter 3.50.1 到 `E:\flutter`；编译 Windows 端还需要 VS 2022「使用 C++ 的桌面开发」组件（需你确认，见第 4 节）。
2. 生成并提交 `ios/`、`android/`、`windows/` 原生目录，统一包名；把 Info.plist 中的配置（ProMotion、文件 App 导入）固化进仓库。
3. `file_picker` 升级到 `^13.4.1`，同时更新到其他依赖的最新兼容版本（例如 `perfect_freehand` 2.5.2）。
4. CI：固定 Flutter 版本；新增 `analyze + test` 前置 job；IPA 文件名从 `pubspec` 版本号自动生成。
5. 统一版本号和 README。

**验收**：三端 CI 全绿；本地 `flutter analyze` 0 warning，`flutter test` 全部通过。

### Phase 1：稳定性与数据安全（约 3–4 天，最高优先）

目标：保证 App 能启动、写的字不错位、不丢笔记。

1. **C1** 存储层切换为自带 SQLite（含 FTS5 和 trigram），建立 `onUpgrade` 迁移框架（M3）。
2. **C2** 修复缩放后的坐标问题，并补充测试。
3. **C3** 每页串行写队列 + 防抖合并写入；处理加载中书写的竞态；加载请求去重。
4. **C4** PDF 资料库导入（复制进 App 目录 + SHA-256 作为文档 ID + 相对路径），以及最近文档列表。
5. **H3** 网络异常降级、超时、停止生成按钮。
6. **H2** 只保存成功的回复；问答自动入库改为可配置。
7. **H6** API Key 改为安全存储。

**验收**：Android 真机或模拟器能启动并正常读写；「缩放后书写」测试通过；快速连写 200 笔后杀进程重启，笔迹完整；删除并重新导入同一 PDF，笔记仍在。

### Phase 2：手写体验，补齐 Goodnotes 核心能力（约 1–2 周）

1. **H4** 渲染性能：Path / Picture 缓存，增量绘制；建立性能基准（单页 2000 笔时书写帧率）。
2. 橡皮擦：改为线段命中检测；支持局部擦除（切分笔迹）和选择性擦除（只擦荧光笔或只擦钢笔）；增加重做。
3. 荧光笔：荧光笔单独放在一层并画在钢笔层下方，实现真正的「不遮挡文字」（M9）。
4. 防误触：检测到触控笔后自动开启（M7）。
5. 压感调校：做一个开发调试面板，实时调节 `thinning` / `smoothing` / `streamline` 和压感曲线，配合你在 iPad 真机上的试写反馈定参数。
6. 停顿自动规整形状（直线、圆、矩形、箭头）；多种笔型（钢笔、圆珠笔、毛笔）。
7. Apple Pencil 双击切换橡皮：Flutter 没有暴露 `UIPencilInteraction`，需要写一个小的 iOS 原生插件。

### Phase 3：AI 质量（约 1–2 周，可与 Phase 2 并行）

1. **H1** 中文检索修复（trigram 或二元组分词），并补充中文测试。
2. **H5** 精确的单页截图（离屏渲染 + 笔迹合成 + JPEG 压缩）；可选附带相邻页缩略图。
3. **M5** 支持 Markdown 和 LaTeX 渲染。
4. **M1** embedding 改为 BLOB 存储 + 内存缓存 + 批量请求 + 区分 task type。
5. **M8** 抽象出模型提供方接口：Gemini、OpenAI 兼容接口、本地 Ollama。
6. 记忆治理：后台记忆巩固；提供记忆管理界面（查看、删除、移动到其他作用域）；修复切换项目后记忆的归属（M2）。
7. 「辅助修改」闭环：把 AI 生成的总结或公式卡片写入 `aiOverlay` 图层。

### Phase 4：书库与授信源（约 1–2 周）

多级书架和文件夹、标签、文档搜索；解析 OPDS / JSON 授信源；下载时做 SHA-256 校验并支持断点续传。

### Phase 5：同页绘画引擎（长期）

在 `PageLayer` 下实现 `rasterBlock` 局部画框，再演进到稀疏四叉树瓦片 LOD；用 Impeller + GLSL Fragment Shader 实现带纹理、可湿混的笔刷和图层混合模式。建议在 Phase 2 的渲染缓存稳定之后再启动。

---

## 4. 需要你确认的问题

1. **本地开发环境**：是否在 E 盘安装 Flutter SDK（`E:\flutter`，约 3 GB）？编译 Windows 端还需要 VS 2022 C++ 组件（约 8 GB）。如果不装，所有验证都只能依赖 GitHub CI，每次迭代要多等 5 分钟左右。
2. **存储层方案**：建议采用 `sqlite3` 3.x + `sqflite_common_ffi`（改动最小，保留现有 SQL）；另一个选项是迁移到 `drift`（类型安全、迁移工具更完善，但改动较大）。
3. **iPad 上是否已有真实笔记**：如果你已经在 v0.2.1 上写了需要保留的笔记，Phase 1 需要额外编写一个旧数据迁移步骤。
4. **代码提交方式**：直接推送到 `main`，还是每个 Phase 开一个分支，以 PR 形式合并？推送需要本机已登录 GitHub。
5. **问答自动入库**：保留「每轮问答自动写入记忆」（加开关），还是改为只有手动点击归档才保存？
