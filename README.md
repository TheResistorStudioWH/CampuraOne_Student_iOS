# Campura One — 学生端 iOS / watchOS

[中文](#中文) · [English](#english)

---

## 中文

Campura One 学生端的原生 Swift 实现：iOS 18+ 主应用、watchOS 11+ 配套应用与 Live Activity。后端为自托管的 PHP 8 + MySQL 服务，每套实例只服务一所学校。

按商业转型规划，iOS 学生端保持维护：是否继续投入国际版功能由试点学校的设备条件与付费意向决定。

## 为什么使用二进制 XCFramework

本仓库以公开源码形式发布，并接受法律与社区监督。为兼顾这一点与出海后的数据隐私要求，工作室的两个私有工具库 **PetaToolKit** 与 **PetaKitUIX / PetaKitWatchUIX** 不再以在线源码包形式引用，改为随仓库提交的**静态二进制 XCFramework**：

- 私有库的源码不进入公开仓库，也不需要任何私有访问权限即可构建本应用。
- 公开仓库中不含私有源码，构建过程不依赖私有 Git 凭据或私有仓库网络访问。
- 仓库内容可被完整审阅；私有组件以编译产物加公开模块接口的形式存在，其授权另行声明。
- 学校自托管部署时，客户端只连接本校服务器，不回退到共享服务器。

二进制组件不含源码，但仍包含可分析的二进制与公开 Swift 接口，不构成技术上的防提取手段；其使用受 [Frameworks/NOTICE.psynz.md](Frameworks/NOTICE.psynz.md) 的单独声明约束。

## 依赖

| 依赖 | 方式 | 说明 |
| --- | --- | --- |
| PetaToolKit | 本地二进制 `Frameworks/` | 设备、时间与触觉工具 |
| PetaKitUIX | 本地二进制 `Frameworks/` | iOS UI 组件 |
| PetaKitWatchUIX | 本地二进制 `Frameworks/` | watchOS UI 组件 |
| DeviceKit | 公开包（固定修订） | watchOS 侧由 `Frameworks/Package.swift` 声明 |
| Alamofire、SwiftyJSON、MarkdownUI、BottomSheet、PagingView、CamapKit | 公开远程包 | 版本见 `Package.resolved` |

`Frameworks/` 是 `psynz sdk build` 生成的本地 Swift Package，通过 `XCLocalSwiftPackageReference "Frameworks"` 接入工程；`import PetaToolKit` 等语句保持不变。构建记录见 [Frameworks/build-manifest.json](Frameworks/build-manifest.json)。

更新私有库时运行：

```sh
psynz sdk build --path . --platforms ios,watchos \
  --products PetaToolKit,PetaKitUIX,PetaKitWatchUIX
```

私有源码位置通过环境变量 `PETA_TOOLKIT_PATH` / `PETA_KITUIX_PATH` 指定，**不要写入工程配置或提交到仓库**。

## 构建与运行

需要 Xcode 26.3 或更高版本。

| Scheme | 用途 |
| --- | --- |
| `CampuraOne` | 正式在线版，连接学校服务器 |
| `CampuraOneDemo` | 离线彩排版，本地演示数据，无需账号与服务器 |
| `CampuraOneWatch` | watchOS 配套应用 |

离线彩排版的用法与验收方式见 [OFFLINE_DEMO.md](OFFLINE_DEMO.md)。

## 学校定制构建

- 学校服务器地址通过构建配置 `CAMPURA_API_BASE_URL` 注入，必须是规范化的 HTTPS 源。**共享源码中没有生产回退地址**；缺失或非法配置时显示错误且不发起业务请求。App Transport Security 使用系统默认值，不允许任意 HTTP 加载。
- 手表构建额外覆盖 `CAMPURA_WATCH_USER_NAME` 与 `CAMPURA_WATCH_PASSWORD`，由 `Configuration/CampuraOneWatch-Info.plist` 写入 Watch 产物。这些值会进入安装包，只适合受控的学校分发。
- 保存的学生令牌、手表缓存、降价关注与 Live Activity 作用域都绑定到学校源，不同服务器之间不会复用数据。
- 商店通用包与手动选择学校流程暂缓；未经新的产品与法律决定，不应添加学校选择器。
- 学校签名、证书、provisioning profile、分发渠道与升级流程尚未实现或核实。

## 校园地图与导航

- 正式版通过学校 HTTPS 源的公开地图 v1 清单同步已发布的 CAMAP 整包。首次同步成功后，在原有登录入口可用的前提下，断网重启可在地图页查看上次核验的校园图。系统清理缓存后需重新联网。离线不包含 MapKit 底图、商户绑定、路线、广告或学生资料。
- 清单和整包请求不带学生令牌。更新前核对学校源、实例、版本、响应头、长度、SHA-256 和 CamapKit 校验结果，复核清单后原子替换。明确下架或未发布会移除旧图。断网时无法即时得知下架。Demo 继续使用内置资源。
- [公开地图验证说明](Tests/PublicCampusMap.md)包含离线回归命令、合成夹具和待验证边界。
- 地图右侧菜单提供融合、仅绘制图、仅原地图三种模式，共用 MapKit 相机与投影。
- 没有真实 MapKit 绑定时使用 SDK 的近似反算作为临时摆放初始值，并持续显示「未校准，仅供示意」。**高德原点不能直接当作 MapKit 原点，近似转换也不等于正式校准。**
- 临时摆放仅用于视觉对齐，不写回 SDK、文件或服务器，也不用于转换 GPS 起点。
- 内容详情、商户/商品/促销面板与基础路线预览已接入；正式导航引导与途经推荐 UI 仍待单独设计与接入。

## 许可与权利

本仓库当前适用 [LICENSE](LICENSE)（源码公开许可，版本 1.0，2026-12-07）。为保证项目正常开发与协作，当前暂时使用该自定义许可：源码公开可见，便于开发、评审与教学演示；版权归 Lin Shay（LShayc1owN）所有。

该许可是 **source-available 许可，不是 OSI 认可的开放源代码许可**：允许查看、阅读、本地复制与私下修改用于个人非商业学习研究；商业使用、生产部署与再分发均未获授权，须另行取得书面许可。

这一限制是**刻意为之**：仓库公开可见、接受法律与社区监督，同时保留署名与权利归属，防止他人冒领或挪用本项目及 Codex 协助产出的劳动成果。许可条款的变更由权利人决定并另行发布，本 README 不代替许可文本，也不预设未来的许可方向。

署名、开发历史与实际贡献必须如实陈述；第三方代码、依赖、素材及单独许可材料继续适用各自的授权条款。

- [AUTHORS.md](AUTHORS.md) — 作者与贡献声明
- [GOVERNANCE.md](GOVERNANCE.md) — 项目治理与对外代表权
- [HISTORICAL_RIGHTS.md](HISTORICAL_RIGHTS.md) — 历史版本权利声明与提交清单
- [Frameworks/NOTICE.psynz.md](Frameworks/NOTICE.psynz.md) — 二进制组件的独立授权说明

## 文档

`Docs/` 为本地工程文档目录（未纳入版本控制）。私有库接入与调用迁移记录见 [Docs/peta-kit-migration.md](Docs/peta-kit-migration.md)，地图与导航见 [Docs/navigation.md](Docs/navigation.md)，广告见 [Docs/advertisements.md](Docs/advertisements.md)，watchOS 见 [Docs/watchOS.md](Docs/watchOS.md)。工作区层面的架构、待办与分发方案见上级目录的 `docs/chat-migration/`。

---

## English

The native Swift implementation of the Campura One student app: an iOS 18+ main app, a watchOS 11+ companion and a Live Activity. The backend is a self-hosted PHP 8 + MySQL service, and each instance serves exactly one school.

Under the commercial transition plan the iOS student app is maintained: whether to invest in international features depends on pilot schools' device conditions and willingness to pay.

## Why binary XCFrameworks

This repository is published as public source and accepts legal and community oversight. To reconcile that with data-privacy requirements when going abroad, the studio's two private tool libraries **PetaToolKit** and **PetaKitUIX / PetaKitWatchUIX** are no longer referenced as online source packages; they are committed with the repository as **static binary XCFrameworks**:

- The private libraries' source does not enter the public repository, and building this app requires no private access at all.
- The public repository contains no private source, and the build depends on neither private Git credentials nor private repository network access.
- The repository contents can be reviewed in full; private components exist as compiled artifacts plus public module interfaces, with their authorization declared separately.
- In school self-hosted deployments the client connects only to its own school server and never falls back to a shared server.

The binary components contain no source but still include analysable binaries and public Swift interfaces, so they are not a technical anti-extraction measure; their use is governed by the separate notice at [Frameworks/NOTICE.psynz.md](Frameworks/NOTICE.psynz.md).

## Dependencies

| Dependency | Integration | Notes |
| --- | --- | --- |
| PetaToolKit | Local binary `Frameworks/` | Device, timing and haptics helpers |
| PetaKitUIX | Local binary `Frameworks/` | iOS UI components |
| PetaKitWatchUIX | Local binary `Frameworks/` | watchOS UI components |
| DeviceKit | Public package (pinned revision) | Declared by `Frameworks/Package.swift` for watchOS |
| Alamofire, SwiftyJSON, MarkdownUI, BottomSheet, PagingView, CamapKit | Public remote packages | Versions in `Package.resolved` |

`Frameworks/` is the local Swift Package generated by `psynz sdk build` and wired into the project through `XCLocalSwiftPackageReference "Frameworks"`; statements such as `import PetaToolKit` are unchanged. The build record is [Frameworks/build-manifest.json](Frameworks/build-manifest.json).

To update the private libraries run:

```sh
psynz sdk build --path . --platforms ios,watchos \
  --products PetaToolKit,PetaKitUIX,PetaKitWatchUIX
```

Private source locations are given through the `PETA_TOOLKIT_PATH` / `PETA_KITUIX_PATH` environment variables and **must not be written into project configuration or committed**.

## Build and run

Xcode 26.3 or later is required.

| Scheme | Purpose |
| --- | --- |
| `CampuraOne` | Formal online build, connects to the school server |
| `CampuraOneDemo` | Offline rehearsal build, local demo data, no account or server |
| `CampuraOneWatch` | watchOS companion app |

Usage and acceptance of the offline rehearsal build are in [OFFLINE_DEMO.md](OFFLINE_DEMO.md).

## School-specific builds

- The school server address is injected through the `CAMPURA_API_BASE_URL` build setting and must be a normalized HTTPS origin. **The shared source has no production fallback**; missing or invalid configuration shows an error and makes no business request. App Transport Security uses system defaults with no arbitrary-load exceptions.
- Watch builds additionally override `CAMPURA_WATCH_USER_NAME` and `CAMPURA_WATCH_PASSWORD`, written into the Watch product by `Configuration/CampuraOneWatch-Info.plist`. These values are embedded in the app and are suitable only for controlled school distribution.
- Saved student tokens, watch caches, price-watch storage and Live Activity scopes are all bound to the school origin, so data is never reused across servers.
- The shared store build and manual school selection are deferred; do not add a school selector without a new product and legal decision.
- School signing, certificates, provisioning profiles, distribution channels and upgrade flows are neither implemented nor verified.

## Campus map and navigation

- The school build syncs a public v1 manifest and a complete CAMAP package over the configured HTTPS origin. After the first successful sync, the existing signed-in map tab can restore the last verified drawing offline until the OS evicts the cache. Apple basemap tiles, merchant bindings, routes, ads and student data are outside this cache.
- Manifest and package requests carry no student token. A replacement requires origin, instance, version, header, byte count, SHA-256 and CamapKit checks plus a final manifest confirmation. An explicit withdrawal or empty publication removes the old drawing when received. Demo keeps using its bundled data.
- See [public map checks](Tests/PublicCampusMap.md) for the offline regression command, fixtures and remaining validation.
- The map's right-side menu offers fused, drawing-only and basemap-only modes sharing one MapKit camera and projection.
- Without a real MapKit binding the SDK's approximate inverse provides an initial temporary placement and the map keeps showing "未校准，仅供示意" (uncalibrated, illustrative only). **An AMap origin cannot be treated as a MapKit origin, and approximate conversion is not formal calibration.**
- Temporary placement is for visual alignment only; it is never written back to the SDK, files or the server, and never used to convert a GPS origin.
- Content detail, merchant/product/promotion panels and basic route preview are integrated; formal navigation guidance and the optional-stop recommendation UI still need separate design and integration.

## License and rights

This repository is currently covered by [LICENSE](LICENSE) (source-available license, version 1.0, 2026-12-07). To keep development and collaboration working, this custom license is used for now: the source is publicly visible for development, review and teaching demonstrations, while copyright remains with Lin Shay (LShayc1owN).

That license is a **source-available license, not an OSI-approved open source license**: viewing, reading, local copying and private modification for personal non-commercial learning and research are permitted; commercial use, production deployment and redistribution are not authorized and require separate written permission.

This restriction is **deliberate**: the repository is publicly visible and accepts legal and community oversight, while attribution and rights ownership are retained so that others cannot falsely claim or appropriate the work of this project and of the Codex-assisted output. Changing the license terms is the rights holder's decision and would be published separately; this README does not replace the license text and does not presuppose a future licensing direction.

Attribution, development history and actual contributions must be stated truthfully; third-party code, dependencies, assets and separately licensed materials remain subject to their own terms.

- [AUTHORS.md](AUTHORS.md) — authorship and contribution statement
- [GOVERNANCE.md](GOVERNANCE.md) — governance and external representation
- [HISTORICAL_RIGHTS.md](HISTORICAL_RIGHTS.md) — historical rights and commit register
- [Frameworks/NOTICE.psynz.md](Frameworks/NOTICE.psynz.md) — separate authorization notice for the binary components

## Documentation

`Docs/` is the local engineering documentation directory (not under version control). Private library integration and call migration are in [Docs/peta-kit-migration.md](Docs/peta-kit-migration.md), map and navigation in [Docs/navigation.md](Docs/navigation.md), advertisements in [Docs/advertisements.md](Docs/advertisements.md) and watchOS in [Docs/watchOS.md](Docs/watchOS.md). Workspace-level architecture, backlog and distribution plans are in `docs/chat-migration/` one level up.
