# Kacha（咔嚓）

基于 **Swift + AppKit / SwiftUI + ScreenCaptureKit + CoreImage** 打造的原生 macOS 菜单栏截图与矢量标注工具。

## 核心特性

- **瞬时屏幕冻结（Freeze-Screen Capture）**：按下全局快捷键（默认 `⌘⇧2`）瞬间采集多显示器 `@2x` Retina 物理像素画面与窗口层级快照，轻松定格右键菜单、悬浮态或动态画面。
- **窗口智能吸附 & 自由选区**：鼠标悬停自动按 Z-Order 识别并高亮窗口（单击一键锁定窗口，支持切换 macOS 原生圆角裁剪）；拖拽自由框选，支持 8 个边缘控制点像素级微调。
- **像素级取色放大镜（Loupe）**：`11 × 11` 物理像素网格放大镜、中心十字准星、实时尺寸标签与 `#RRGGBB` 色值预览（悬停时按 `C` 键可直接复制光标处 HEX 色值）。
- **矢量标注引擎 + CoreImage 马赛克**：
  - 矩形框、椭圆框、渐变粗细燕尾矢量箭头、自动递增序号徽章（`1`, `2`, `3`…）、原地内联文字输入、GPU 加速马赛克涂抹打码；
  - 无限次 `⌘Z` / `⌘⇧Z` 撤销重做，支持点选已有标注拖拽移动或 `Delete` 删除；
  - SwiftUI 毛玻璃浮动工具栏，靠近屏幕边缘自动翻转避让。
- **Retina 144-DPI 无损导出**：按 `Enter` / `⌘C` / 双击选区一键写入剪贴板（保留 `@2x` 清晰度与 `1:1` 逻辑尺寸），或按 `⌘S` 保存高清 PNG。

## 构建与运行

```bash
# 运行全部单元测试
swift test

# 编译 Release 版本并打包签名 Kacha.app
./scripts/build_app.sh release

# 一键打包分发版 DMG 安装映像与 ZIP 归档（含 Universal 双架构二进制）
./scripts/package_dmg.sh

# 启动菜单栏应用
open build/Kacha.app
```
