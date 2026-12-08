# Peta Kit 调用迁移（2026-12-08 更新）

## 依赖方式：本地二进制 XCFramework

两个 Kit 已不再通过 GitHub 远程包引入，改为与 FanTastiMac 相同的本地二进制方式：

- `Frameworks/` 是 `psynz sdk build` 生成的本地 Swift Package，含 `PetaToolKit.xcframework`、`PetaKitUIX.xcframework`、`PetaKitWatchUIX.xcframework`、包装 target 与 `build-manifest.json`。
- Xcode 工程用 `XCLocalSwiftPackageReference "Frameworks"` 引用；原两个私有 `XCRemoteSwiftPackageReference` 已移除，`Package.resolved` 不再包含它们。
- 当前产物源码提交：PetaToolKit `71056d1fb99d2ce57608d37bcd4801142e1662af`、PetaKitUIX / PetaKitWatchUIX `c2b805141eb45797ad526dc5c9d4a451d4d8a5db`（此前锁定为 `ee0d854…` / `0ec57a73…`）。
- 平台为 iOS + watchOS，含真机与模拟器切片；watchOS 通过包内固定的公开 DeviceKit 修订 `19528aa07e14` 链接。
- `import PetaToolKit` / `PetaKitUIX` / `PetaKitWatchUIX` 语句保持不变。

更新 Kit 时运行 `psynz sdk build --path . --platforms ios,watchos --products PetaToolKit,PetaKitUIX,PetaKitWatchUIX`，私有源码位置用 `PETA_TOOLKIT_PATH` / `PETA_KITUIX_PATH` 指定，不要写入工程配置。

注意：`psynz sdk check` 在当前版本会对已发布目录报告 artifact hash 不符。原因是 `SDKFiles.digest` 用未解析的 `root.path`（`/var/folders/…`）去截取 `FileManager.enumerator` 返回的已解析路径（`/private/var/folders/…`），相差 8 个字符，导致 manifest 记录的文件名被截断。产物本身完好，manifest 的 `files` 项可正常校验；这是工具缺陷，不是产物问题。

## 本轮新增替换（新版 Kit 能力）

## 已统一的调用

| 原写法 | 当前写法 | 保留的行为 |
| --- | --- | --- |
| `jumpView(to:)` | `naviLink(to:)` | 重要通知详情导航及其按钮样式 |
| `TapLight()` / `TapSoft()` | `Haptics.play(.light/.soft)` | 原触觉类型及调用顺序 |
| `TapSucceed()` | `Haptics.play(.success)` | light 后延迟 0.2 秒 rigid；不是 `.systemSuccess` |
| `DispatchAfter(after:)` | `DispatchQueue.main.asyncAfter(deadline:)` | Tab 动画原来的 0.1 / 0.3 / 0.6 秒延时及主队列执行 |
| `ClassNowTime().timeString` | 保存一次 `Date()`，由 `Calendar.current` 读取小时 | 首页原有问候时间区间、文案及视图生命周期内的时间快照 |
| 无 role 的普通 `Button` | `Text` / `Label` / 原标签视图的 `.beButton` | 原内容、modifier 所属层级、按钮样式、动作顺序及无障碍信息 |
| `Button(_:role:action:)` | `Text` / `Label` 的 `.beButton(role:_:)` | 新版 `beButton` 支持 role；保留 `cancel` / `destructive` 语义（LoginView、ContentRouteActions、CampusMapControls、RouteJourneyCard） |
| `ForEach(Array(x.enumerated()), id: \.element.id)` | `ForEachWithIndex(x, id: \.id)` | 元素 ID 身份不变，索引语义一致（RoutePreviewPanel、RouteJourneyCard、PriceWatchDetailView） |

iOS 的 UI 文件导入 `PetaKitUIX`，watchOS 导入 `PetaKitWatchUIX`；触觉和尺寸工具仍导入 `PetaToolKit`。不在 App 内增加旧名称的兼容别名。

## 有意保留的原生写法

- `NavigationLink(value:)`：保留 Watch 导航选择与目标解析。
- 目标闭包形式的 `NavigationLink`：Kit 的 `naviLink(to:)` 接收已经构造的值，不能替代延迟创建；尤其磁贴通知设置的初始化会读取当前偏好。
- `onTapGesture` / 优先或同时手势：不改成 Button，以免改变手势竞争、命中和无障碍语义。
- `ForEach(days.indices, id: \.self)` 等以位置作为身份的循环：`ForEachWithIndex` 以元素 ID 作为身份，不能直接替换。Watch 日历的 `[Date?]` 无稳定 ID，继续使用位置身份。
- `Chart` 内的 `ForEach(Array(compared.enumerated()), id: \.element.id)`：换成 `ForEachWithIndex` 会让 Swift 编译器在深层 Chart 嵌套中类型检查超时，故保留原生写法（`PriceWatchDetailView.chart`）。
- `ForEachWithIndex` 的 content 闭包不是多语句 `@ViewBuilder`，需要多条顶层视图时用 `Group` 包裹（`RouteJourneyCard`）。
- 用于布局、坐标和绘制的 `GeometryReader` 不替换为异步上报尺寸的 `readSize`；偏移/锚点 PreferenceKey 也不等于读取尺寸。首页已有的 `readSize` 保留。
- 日期轨道、课表、广告堆叠、波浪组件及天气图标保留业务实现；不因 Kit 出现同类组件就改变当前视觉、布局或手势。
- 可取消的 `.task` / `Task.sleep` 保留；新 Kit 已移除延时包装，不另造包装替代。

## 验证

本轮已通过 Xcode 26.3 Debug 编译（关闭签名、使用本地二进制 XCFramework）：

- `CampuraOne`：generic iOS Simulator，包含嵌入的 Watch App。
- `CampuraOneWatch`：generic watchOS Simulator，独立 scheme。
- `CampuraOneDemo`：generic iOS Simulator。
- `git diff --check`；Swift 源码中已无被移除的 Kit API 调用。

构建产物放在 `/private/tmp`，完成后清理。

尚未验证真机触觉、动画及屏幕阅读器体验。构建产物放在 `/private/tmp`，完成后清理。
