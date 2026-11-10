# Paste

仅在本机保存历史的原生 macOS 剪贴板管理工具。

项目路径：`/Users/developer/macos_project/Paste/`

使用 Swift 开发，SwiftUI 构建界面，AppKit 处理菜单栏、底部面板、剪贴板和应用焦点。最低系统版本初步设为 macOS 14，无第三方依赖。

## 开发状态

已完成需求整理、首版界面设计及原生工程骨架。当前可以运行菜单栏、底部面板和设置窗口，支持外观选择。剪贴板采集、历史存储、卡片及粘贴功能尚待接入。

完整任务及验收条件见 [开发任务清单](DEVELOPMENT_TASKS.md)。

## 界面设计

界面采用中性背景、底部浮动面板和横向内容卡片，以系统字体和少量蓝色强调表达状态。

- [界面设计规范](Design/UI_DESIGN.md)：页面结构、尺寸、配色、动效、键盘交互及原生实现约束。
- `Design/paste-ui.html`：可编辑的交互原型片段，供聊天预览及后续设计维护使用。
- `Design/index.html`：可用浏览器打开的交互预览；图标加载需要联网。
- `Design/Previews/`：浅色、深色、设置、内容预览及紧凑布局截图。

原型使用示例内容，不访问真实剪贴板，不修改系统设置，不代表原生应用性能已验收。

## 首版范围

- 菜单栏常驻、快捷键唤起底部横向卡片面板。
- 文本、链接、图片和文件引用的本地历史记录。
- 搜索、分类、预览、收藏、删除及再次粘贴。
- 暂停记录、应用排除、保存期限和容量管理。
- 不提供账号、云服务或跨设备同步。

文件引用只记录位置，不备份或修改原文件。应用自己的历史数据计划存放在用户 Application Support 目录中，与源代码分开。

## 编译与运行

使用 Xcode 26.1.1 或兼容的 Xcode 打开 `Paste.xcodeproj`，选择 Paste scheme 后运行。最低目标系统为 macOS 14。默认运行参数 `--show-panel` 会在启动时打开面板。

```sh
xcodebuild -project Paste.xcodeproj -scheme Paste -configuration Debug -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
open build/Build/Products/Debug/Paste.app --args --show-panel
```

验证真实窗口生命周期：

```sh
./build/Build/Products/Debug/Paste.app/Contents/MacOS/Paste --smoke-test
```

该检查使用独立应用进程，检查面板边界、窗口复用、关闭重开及菜单暂停状态，输出 JSON 并退出。它不访问剪贴板。完整流程和多显示器视觉检查仍需继续完成。

Release 构建将上述配置改为 `Release`。当前为本机开发版本，尚未配置分发签名和公证。构建输出位于被 Git 忽略的 `build/` 目录。
