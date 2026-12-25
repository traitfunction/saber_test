# 可反馈给 Saber 上游开源社区的通用模块（Upstream Contributions）

> 本文档列出了从**三星平板专用版（`exp/tabs8-main`）**中摘取出来的、**零设备耦合、独立可测、可直接向 [`saber-notes/saber`](https://github.com/saber-notes/saber) 提交 PR** 的通用模块。  
> 所有模块与文档由 **Antigravity（Google DeepMind AI 助手）** 实现与整理。

---

## 已拆分的 `contrib/*` 分支（均基于 `saber-notes/saber:main`）

| 分支名 | 模块与用途 | 包含文件 | 依赖与测试 | 对比/提 PR 链接 |
|---|---|---|---|---|
| `contrib/pdf-internal-link-parser` | **纯 Dart PDF 内部链接与命名目标解析器**<br>补齐 PDFium/`pdfrx` 在 PDF 1.4/1.5 裸 `/Dest`、`/Catalog/Dests`、`/Names/Dests`、`/XYZ`、`Fit*` 场景下 `loadLinks()` 返回空数组的问题 | `lib/data/editor/pdf_internal_link_parser.dart`<br>`test/pdf_internal_link_parser_test.dart` | 零新增依赖<br>`flutter test test/pdf_internal_link_parser_test.dart` | [Compare & PR](https://github.com/saber-notes/saber/compare/main...traitfunction:saber_test:contrib/pdf-internal-link-parser) |
| `contrib/smart-shape-recognizer` | **A+B 混合智能形状识别器**<br>结合几何规则（直线/矩形/菱形/圆/椭圆/直角三角形）与 `$P` 多笔画个人模板点云识别，支持 JSON 持久化 | `lib/data/tools/smart_shape_recognizer.dart`<br>`test/smart_shape_recognizer_test.dart` | 零新增依赖<br>`flutter test test/smart_shape_recognizer_test.dart` | [Compare & PR](https://github.com/saber-notes/saber/compare/main...traitfunction:saber_test:contrib/smart-shape-recognizer) |
| `contrib/toast-bubble` | **轻量级悬浮胶囊提示（`ToastBubble`）**<br>替代占满宽度的厚重 `SnackBar`，自动淡入淡出、不推挤编辑器布局 | `lib/components/editor/toast_bubble.dart` | 仅依赖 `material_ui` | [Compare & PR](https://github.com/saber-notes/saber/compare/main...traitfunction:saber_test:contrib/toast-bubble) |
| `contrib/floating-pomodoro-timer` | **自适应 Material 3 悬浮番茄钟与专注记录组件**<br>1:1 高刷触控/手写笔拖拽、浅/深色毛玻璃主题自适应、收起胶囊/展开面板、持久化记录与连续打卡统计 | `lib/data/editor/pomodoro_controller.dart`<br>`lib/components/editor/floating_pomodoro_overlay.dart`<br>`lib/components/editor/toast_bubble.dart`<br>`test/pomodoro_controller_test.dart` | 需在 `lib/data/prefs.dart` 中添加一个 `pomodoroRecordsJson` `PlainStow`（分支内已含最小补丁）<br>`flutter test test/pomodoro_controller_test.dart` | [Compare & PR](https://github.com/saber-notes/saber/compare/main...traitfunction:saber_test:contrib/floating-pomodoro-timer) |

---

## 为什么没有把三星平板专用改动直接塞进 PR？
- S Pen 定制工具栏布局、QQ/微信 `content://` 特定 MIME 处理、本地 `.saberpack.json` 私有配置与 Android WebView 沙盒插件桥接偏向个人与特定设备体验，保持在 **`exp/tabs8-main`（三星平板专用版）** 更清晰。
- 上述 4 个 `contrib/*` 分支改动极小、职责单一、无破坏性更改，更符合上游维护者 `adil192` 的审查习惯。

## 提交上游 PR 前建议
1. 点击上方对应分支的 **Compare & PR** 链接预览 diff；
2. 建议优先提交 **`contrib/pdf-internal-link-parser`**（痛点明确、纯 Dart 零侵入、带完整单测，最容易被上游合并）；
3. 若使用 GitHub CLI 提交 PR，可运行例如：
   ```bash
   gh pr create --repo saber-notes/saber --head traitfunction:contrib/pdf-internal-link-parser --base main \
     --title "feat(pdf): add pure-Dart fallback parser for internal PDF links & named destinations"
   ```
