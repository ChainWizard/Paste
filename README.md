# Paste

仅在本机保存历史的原生 macOS 剪贴板管理工具。

项目路径：`/Users/developer/macos_project/Paste/`

使用 Swift 开发，SwiftUI 构建界面，AppKit 处理菜单栏、底部面板、剪贴板和应用焦点。最低系统版本初步设为 macOS 14，无第三方依赖。

## 开发状态

已完成原生工程、四类剪贴板采集和本地历史存储。当前可使用菜单栏打开底部面板，浏览和搜索真实记录、组合分类与收藏筛选、查看四类完整预览、删除和确认清空历史，并重新复制内容。全局快捷键、直接粘贴和完整设置仍在开发。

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

## 本地历史与核心检查

正常启动后开始记录新的文本、HTTP/HTTPS 链接、图片和文件引用。启动前及暂停期间的剪贴板内容不会补录。历史存放在 `~/Library/Application Support/Paste/`；文件引用不备份原文件。默认保留 30 天、1000 条和 500 MB 内容，收藏不自动过期；文本最多 1 MB，图片最多 20 MB 和 4000 万像素。

浏览面板期间保持卡片顺序，新内容通过“显示新记录”按钮刷新，避免选择被打断。图片原件和缩略图由后台处理；删除历史不会删除用户原文件。

```sh
swift test
./build/Build/Products/Debug/Paste.app/Contents/MacOS/Paste --pipeline-smoke-test
```

核心测试使用独立的命名剪贴板和临时目录。保存退出检查使用临时历史目录、关闭真实剪贴板采集，验证排队保存完成后进程退出。验证范围与结果见 [验证记录](Docs/VALIDATION.md)。

## 原生浏览与预览

- 点击卡片选择，双击或按空格预览；左右方向键选择卡片。
- 输入文字或按 `⌘F` 聚焦搜索；搜索框内方向键保留文本编辑行为，按下方向键返回卡片选择。
- 回车或复制按钮重新写入剪贴板，然后手动回原应用按 `⌘V`。直接粘贴仍在开发。
- `Esc` 关闭预览或面板；预览关闭后保留卡片选择。
- 右键卡片可以预览、复制、收藏或删除。面板右上角更多菜单提供清空普通历史和清空全部历史，两者都需要确认。
- 图片仅在本地生成预览；文件只保存引用，原文件失效时阻止复制并提示位置。

生成使用隔离样例数据的真实原生截图与交互检查：

```sh
./build/Build/Products/Debug/Paste.app/Contents/MacOS/Paste --ui-smoke-test /tmp/PasteNativePreviews
```

该模式使用临时历史、关闭真实剪贴板采集，生成窗口内容截图和 `verification.json` 后退出。仓库中 `Design/NativePreviews/` 为已检查的原生样例截图；完整原生动画、中文输入法、多显示器、权限与跨应用焦点尚待后续验收。
