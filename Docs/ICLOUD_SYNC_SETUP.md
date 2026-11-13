# iCloud 同步：开发配置与验收

更新：2026-11-13。macOS 同步代码已接入，当前仓库没有 Apple Team、正式 Bundle ID、CloudKit 容器及对应签名。普通本机包可检查界面和本地功能，不能用来验证真实跨设备同步。

## 配置开发环境

1. 在 Xcode → Settings → Accounts 登录具备所需开发能力的 Apple Developer 账户。
2. 为 Paste 注册正式 macOS App ID，确定 Team ID 和 Bundle ID。在目标的 Signing & Capabilities 中添加 iCloud，选择 CloudKit 并创建或关联一个容器，例如 `iCloud.com.yourcompany.Paste`。后续 iPhone / iPad 客户端关联同一个容器；不要把示例标识直接当成已注册标识。
3. 将 `Configuration/iCloud.example.xcconfig` 复制到仓库之外，填写 `DEVELOPMENT_TEAM`、`PRODUCT_BUNDLE_IDENTIFIER`、`PASTE_ICLOUD_CONTAINER`。开发验收使用 `PASTE_ICLOUD_ENVIRONMENT = Development`。模板引用仓库中的 `Paste/Resources/Paste-iCloud.entitlements`。
4. 用该配置构建，让 Xcode 管理匹配 App ID、容器与设备的开发签名和 provisioning profile。确保实际签名包含 CloudKit 服务、正确容器及环境，应用内 Info.plist 的容器标识与之相同。仅在 plist 中填写字符串不足以启用服务。

Apple 的配置说明：[Enabling CloudKit in Your App](https://developer.apple.com/documentation/cloudkit/enabling-cloudkit-in-your-app)、[Enable iCloud / CloudKit](https://help.apple.com/xcode/mac/current/en.lproj/dev52452c426.html)。

示例命令（先替换配置路径，开发配置文件不提交 Git）：

```sh
cd /Users/developer/macos_project/Paste
xcodebuild -project Paste.xcodeproj -scheme Paste \
  -configuration Debug -derivedDataPath build/iCloud \
  -xcconfig /absolute/path/Paste-iCloud.local.xcconfig \
  -allowProvisioningUpdates build
codesign -d --entitlements :- build/iCloud/Build/Products/Debug/Paste.app
open build/iCloud/Build/Products/Debug/Paste.app
```

不要在这个命令中追加 `CODE_SIGNING_ALLOWED=NO`。`Scripts/package-local.sh` 会使用本机 ad-hoc 签名，不是 iCloud 测试包；不要用它重新签名已配置的 CloudKit 应用。分发签名、公证与生产环境需要单独配置和验收。

## CloudKit 数据结构

应用只使用容器的 **privateCloudDatabase**。每个账户使用一个自定义 zone；zone 名含容器与用户记录标识的 SHA-256，不记录 Apple 账户密码。

| Record type | 字段 | 用途 |
| --- | --- | --- |
| PasteGeneration | value: String，cleanup: Int64 | 同步代次与可恢复的云端清空进度 |
| PasteOperation | schema: Int64，generation: String，payload: Asset，digest: String，image: Asset（可选） | 不可变操作、规范 JSON 校验值及图片附件 |

`PasteOperation` recordName 为 `代次_UUID`，重复上传同一操作校验摘要后确认，部分成功只确认已保存记录。JSON schema 为 1；当前实现按 zone change token 获取增量，不依赖查询索引。首次写入开发环境时建立 schema；用测试文本和图片覆盖所有字段，包含清空流程的 cleanup 字段。

开发验证后在 CloudKit Console 检查字段并部署 schema 到 Production，再对实际分发签名及生产容器执行测试。Development 和 Production 数据相互独立，部署 schema 不代表已经完成生产数据验证。参见 [Apple：Deploying an iCloud Container’s Schema](https://developer.apple.com/documentation/cloudkit/deploying-an-icloud-container-s-schema)。

不要通过 Console 单独删除日志记录来模拟正常删除。应用依赖完整日志与删除操作；检测到当前代次日志被外部删除会停止同步。需要清空时使用应用的“清空 iCloud 同步数据”，或在完全隔离的开发环境重新初始化。

## 当前产品行为

- 无既有偏好时开关默认开启，用户关闭后持久保存。没有签名能力时显示“需要配置”；不建立 CloudKit 连接，本地使用正常。
- 配置就绪后新保存的文本、链接、RTF、图片参与同步。旧历史和关闭期间的新记录保持本地；“合并已有历史”显示数量及内容大小，确认后加入同步。复制旧内容命中本地去重时仍保留其本地属性。
- 文件引用与绝对路径不上传；系统权限、语言、快捷键、登录启动和设备隐私配置也不上传。
- 收藏、分类板名称 / 颜色 / 顺序 / 成员关系参与同步。关闭期间对已经参与同步的记录所做修改继续排队，重新开启后合并。
- 账户变化时暂停任务；确认“使用当前 iCloud 账户”后旧日志保存在本机隔离备份，旧记录保留为本地数据，不自动发布到新账户。隔离备份暂没有自动恢复界面。
- 远端内容只更新历史，不写系统剪贴板，不自动粘贴；保留现有浏览选中项和“显示新记录”流程。
- 本机历史期限与容量只清理本机，不生成跨设备删除。尚未上传的内容受保护，可能暂时超出本机容量设置。
- 主动删除生成永久删除标记，同 ID 后续离线编辑也不会复活卡片。文本历史版本仍可在“文本版本与冲突”恢复为新记录；删除卡片不等于立即物理擦除云端版本和附件。
- “清空 iCloud 同步数据”经确认后更换代次、移除云端旧日志 / 附件；联网设备移除对应同步记录。离线旧代次队列不会重新发布，真正只在本地的记录保留。中断的清理会继续，不能把界面空了当作服务端删除已完成。

## 实现与已知边界

`SyncModel` 使用 Lamport 时钟、设备 ID 和操作 ID 做确定性排序。字段独立合并；分类成员关系按分类板独立处理；同字段冲突确定性选取一个展示值，所有文本内容版本仍可恢复。不同设备独立捕获的相同正文保留不同 ID，不根据正文直接吞掉另一设备的元数据。展示时间来自捕获时间，设备时钟偏差可能影响展示顺序，但不决定冲突胜负。

`HistoryRepository` 的 v3 归档把记录、分类板、待上传队列、账户、代次和游标原子保存。v1 / v2 首次迁移先保存 `history-before-icloud.json`；不得用旧应用编辑升级后的库。迁移备份与账户备份属于本地恢复数据，不会随云端清空自动删除。

`SyncCoordinator` 在本地变更、应用激活、账户变化和每约 30 秒运行时检查；失败指数退避并尊重服务端重试间隔。当前未接入 APNs 或 CKSyncEngine，应用退出后不继续同步，不承诺实时送达。断网重启依靠持久队列恢复。

图片在一页校验并下载成功后才显示，失败不推进游标；没有占位卡片或独立附件进度条。沿用本地图片 20 MB / 4000 万像素、文本与 RTF 各 1 MB 的采集限制。缩略图本地生成。每批最多 10 个操作，图片元数据更新可能重复传输图片；流量与大库性能需在真机进一步测量。

当前不可变日志与文本版本尚未压缩，实际本机归档和云端占用会高于设置里可见内容的容量估算。自动缓存重新下载、逐条版本清除、云端统一保留期、附件按需下载 / 蜂窝策略、APNs、版本压缩、iOS / iPadOS 客户端均不属于本次已完成项。不存在“无限历史”或“全部内容端到端加密”的承诺。

## 验收步骤

使用隔离测试账户、测试内容和独立数据目录 / macOS 用户；不要把真实私人剪贴板作为开发实验数据。两台 Mac 安装同版本、同容器、同环境且具有有效签名的应用。

1. 新安装默认开启；关闭、重启仍关闭；未登录、签名错误、断网时本地采集可用且状态真实。
2. A 新增多语言文本、HTTP 链接、RTF、透明图片，B 收到原内容、尺寸及设备名。B 的系统剪贴板不被替换。创建收藏与分类关系并双向修改。
3. B 空库首次接入不覆盖 A；旧本地数据在点击合并前不上传，确认合并后各端可见。文件路径不出现在 CloudKit payload。
4. A 离线新增 / 编辑，正常退出后重开，再联网；确认无丢失、无重传副本。服务端限流、配额耗尽、附件失败后只确认成功记录并可恢复。
5. A / B 并发改不同字段，检查收敛；并发改正文，在版本页找到双方文本并恢复。A 删除后 B 带离线旧编辑回来，卡片不得复活。
6. 缩短 A 本机保留期不删除 B；A 清空云端后第三台离线旧设备回来，不得恢复旧代次。打断清空流程再启动，确认继续完成服务端清理。
7. A 账户退出 / 换 B 账户，不自动上传 A 的队列或历史；确认切换后仅新增内容进入 B。切回原账户的恢复行为人工检查。
8. 五语言、RTL、辅助功能、正常运行期间选择稳定、长历史 / 大附件性能、旧库迁移与升级兼容分别验收。

已完成的隔离自动检查见 [VALIDATION.md](VALIDATION.md)。上述真实服务端与多设备步骤仍待 Apple 开发者配置后执行；iPhone / iPad 联调还需要移动客户端。


### 智能分类兼容更新（2026-11-13）

本地格式现为 v4，智能分类板增加可选规则定义。普通操作仍为 schema 1；规则操作使用 schema 2，CloudKit 的字段结构不变。所有设备应升级后再使用规则同步，旧版遇到 schema 2 会提示更新。规则仅同步定义，匹配结果在各端计算，详见 [内容识别说明](CONTENT_RECOGNITION.md)。
