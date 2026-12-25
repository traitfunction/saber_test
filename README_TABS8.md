# Saber · 三星平板专用增强版（Samsung Galaxy Tab S8 + S Pen）

> **声明 / Attribution**  
> 本分支（`exp/tabs8-main`）基于开源手写笔记软件 [`saber-notes/saber`](https://github.com/saber-notes/saber)（v1.38.0，GPL-3.0），面向 **三星平板（Galaxy Tab S8 / S Pen，Android 16 + One UI 8.0）** 进行了深度定制与体验增强。  
> **本项目增强功能与开源通用模块由 Antigravity（Google DeepMind AI 助手）实现**，与仓库维护者 [`traitfunction`](https://github.com/traitfunction) 协作完成，通过 GitHub Actions 轻量云端编译 APK。

---

## 核心特性一览（v1 ~ v18）

### 1. S Pen 书写与橡皮擦
- **S Pen 侧键按住/切换橡皮擦**，抬笔或松开即恢复原笔具。
- **局部擦除 + 整条擦除**双模式，支持自由调节橡皮擦大小。
- **速度感应动态橡皮擦**（类似 Noteshelf：滑动越快擦除范围越大）。
- **实时橡皮擦范围圈（`EraserCursorOverlay`）**：悬停离开或空闲自动隐藏，不残留残影。
- **形状 O(1) 快速擦除**：对圆形/矩形等几何图形解析命中测试，仅脏页重绘。

### 2. PDF / HTML 学习材料工作流
- **PDF 原生书签保留与目录跳转（`OutlineSheet`）**：修复导入后书签丢失问题。
- **纯 Dart PDF 内部链接解析器（`pdf_internal_link_parser.dart`）**：补齐 PDFium/pdfrx 无法识别的 PDF 1.4/1.5 裸 `/Dest`、`/Catalog/Dests`、`/Names/Dests`、`/XYZ`、`Fit*` 链接（实测 199/199 页内跳转命中）。
- **HTML 静默导入为 PDF**：支持从 QQ / 微信 `content://` 直接打开 PDF 与 HTML，内置 `NotoSansMath-Regular.ttf` 修复数学符号与大括号渲染。
- **背景模板导入**：支持导入 PNG / JPG / WEBP / SVG 作为单页或全部页面背景。

### 3. 单行工具栏、气泡菜单与个性配色
- **单行彩色圆环工具栏**：钢笔、铅笔、荧光笔、形状画笔、激光笔、套索、橡皮、图片、粘贴、文字、**插件中心**等全部收纳进单行工具栏。
- **悬浮气泡样式面板（`ToolbarBubble` / `ToolStyleBubble`）**：每个笔具独立管理笔刷、粗细与颜色，选中态清晰。
- **7 套精选学习配色方案**（经典学术、莫兰迪、斑马淡彩、日系墨水、复古咖啡、日系马克、深色夜读）+ 自定义颜色收藏。
- **全区域拖拽排序**：配色盘、收藏色、笔刷预设、底部工具栏、顶部栏均支持自由排序与显隐控制。
- **3 种激光笔模式**：自动淡出、独立保留（3s/5s/8s/12s）、常驻保留（带一键清除计数胶囊）。

### 4. 截图、粘贴与智能形状
- **多样式区域截图**：框选 / 套索 / 整页，基于 `RepaintBoundary` 极速直出 GPU 纹理，支持分享。
- **零延迟应用内粘贴**：点击当前可视页面指定位置按原尺寸贴入，选中图片带删除胶囊与自适应缩放手柄。
- **120fps 形状画笔与 A+B 智能形状识别**：
  - 12 种常用预设形状（含四方向直角三角形、坐标系、大括号、水平周期波浪线），拖动期间零 `perfect_freehand` 重算；
  - 几何规则 + `$P` 多笔画个人模板混合识别（`SmartShapeRecognizer`）。

### 5. 免重编扩展系统 & 悬浮番茄钟
- **增量扩展包（`SaberPack` `.saberpack.json`）**：导入/导出色盘、笔刷、形状模板与工具栏预设，默认增量合并（不同名追加、同名覆盖并重新启用），支持勾选导入与逐项启停开关。
- **JS 沙盒插件中心（`PluginCenterDialog`）**：导入单个 `.html` 即可扩展小工具（如函数绘图、表格生成），通过 `window.SaberAPI` 安全桥接插图/加书签/提示，弹窗关闭外部误触保护并配有圆角标题栏 `✕`。
- **内置悬浮番茄钟（v17–v18）**：
  - **1:1 丝滑 S Pen/手指拖拽**（本地同步增量累计，修复 240Hz 触控丢失 delta 问题）；
  - **自适应系统 Material 3 浅色/深色毛玻璃主题**（跟随 `ColorScheme` 动态配色）；
  - **收起为胶囊 / 展开为设置面板**：不遮满全屏、不挡书写、截图不穿帮、切换笔记本不中断计时；
  - **持久化专注记录与统计**：自动记录完成轮次、支持手动打卡与当前页加书签，汇总今日时长/轮数、累计小时与连续打卡天数。

### 6. 页面交互与安全自动保存
- **横向/纵向连续滚动切页**，页面末尾一键 `+ 新建一页`。
- **切后台/息屏自动落盘保存**。

---

## 云端编译（GitHub Actions）

本分支配套 [`.github/workflows/build_tabs8.yml`](.github/workflows/build_tabs8.yml)，每次推送至 `exp/tabs8-main` 会自动执行：
1. 修改文件静态分析（`flutter analyze --no-fatal-infos`）
2. 12 套单元测试（`flutter test`）
3. 编译 `arm64-v8a` Release APK 并上传 Artifact `Saber-TabS8-arm64`

安装到平板（开启 USB 调试后）：
```bash
adb install -r Saber-TabS8-arm64.apk
```

---

## 反馈给上游开源社区的通用模块

见 [UPSTREAM_CONTRIBUTIONS.md](UPSTREAM_CONTRIBUTIONS.md)：已将零耦合、带单元测试的通用功能拆分到独立的 `contrib/*` 分支（基于 `saber-notes/saber` `main`），便于审阅与提交 PR。

---

## 致谢与协议
- 上游项目：[Saber (`saber-notes/saber`)](https://github.com/saber-notes/saber)（GPL-3.0）
- 定制开发与开源拆分：**Antigravity（Google DeepMind AI 助手）** & [`traitfunction`](https://github.com/traitfunction)
