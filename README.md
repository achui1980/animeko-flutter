# AniMeow (animeko_flutter)

[Animeko](https://github.com/open-ani/animeko) 的 Flutter 重写版：基于 Bangumi 的追番 /
在线播放客户端。原项目为 Kotlin Multiplatform + Compose Multiplatform，本仓库是从零开始的
Flutter 实现，**当前阶段主要面向 macOS 桌面端**（Android / Windows 产物已在发布流水线中自动构建）。

架构与设计取舍见 `docs/superpowers/specs/` 与 `docs/superpowers/plans/` 下的设计文档，
入口文档：`docs/superpowers/specs/2026-08-27-flutter-migration-phase1-design.md`。

## 功能亮点

- **Bangumi 追番与发现**：OAuth 登录、在看/想看/看过收藏管理、「在看」列表进度条 + 未看集数角标 + 一键续看、播放进度达 85% 自动点格子，以及**季度新番导览**与 **Bangumi 全站 / 高分 / 人气排行榜**。
- **多源聚合与 BT 边下边播**：内置多个在线番剧源（稀饭动漫 / OmoFun / 嘀哩嘀哩 / AGE动漫 / 樱花动漫 / anime1.me）与 Mikan BT/磁力边下边播；支持片源延迟测速与启停排序管理、多线路自动回退，并可按画质（4K / 1080p / 720p / 自动）、字幕语言（简/繁）、视频编码（AVC / HEVC）配置自动选源偏好。
- **专业级播放、智能跳片头片尾与全平台投屏**：内置 **Anime4K 实时超分着色器**（Lite / Balanced / HQ）、**自定义字幕样式**（字号缩放 / 垂直位置 / 描边粗细 / 半透明底框 / ASS 样式覆盖）、**自动识别 OP / ED 与智能跳过**（内嵌章节 + AniList/Aniskip 云端时间轴 + 记忆兜底、进度条区间高亮、智能保留片尾后彩蛋 C-Part 与 5 秒撤销）、**跨平台局域网 DLNA 电视投屏与 macOS 原生 AirPlay 双后端联动**（内置局域网流代理兼容全片源）、**macOS 全局置顶迷你小窗（PiP）与系统媒体中心 / 媒体键联动**、倍速记忆、自动连播下一集、全套键盘快捷键，以及退出时自动回收后台 BT 进程。
- **离线下载、缓存与在线更新**：支持 MP4 / HLS 离线剧集断点续传与并发下载管理、封面磁盘缓存与 BT 临时缓存大小统计及一键清理，以及基于 GitHub Releases 的应用内版本检查。

## 环境要求（本地开发）

| 依赖 | 版本 / 说明 |
| --- | --- |
| Flutter SDK | **推荐 3.41.6**（stable，Dart SDK `^3.11.4`）——已在本仓库端到端验证 |
| Xcode + Command Line Tools | 构建 macOS Runner 必需 |
| Homebrew 依赖 | 见下方 |

> **⚠️ 多个 Flutter SDK 共存的坑**：如果机器上装了多个 Flutter SDK（例如 fvm、
> 手动装的不同版本），务必确认 `which flutter` 解析到的是同一个版本，且
> **交互式 shell 和非交互式 shell（Xcode Run Script 阶段会用非交互式 shell）
> 解析出的 `flutter` 必须一致**——否则同一次构建会混用两个 SDK 的
> `macos/Flutter/ephemeral`，报出类似
> `target 'wakelock_plus' referenced in product 'wakelock-plus' is empty` 的
> 错误。`pubspec.yaml` 里已用 `flutter: config: enable-swift-package-manager: false`
> 固定了插件集成方式（CocoaPods，不受 Flutter 版本默认值影响），但 SDK 本身
> 仍需保持统一。

### 需要额外用 Homebrew 安装的依赖（仅本地开发 / 打包）

```bash
brew install cocoapods     # flutter build/run macos 解析插件 Pod 必需
brew install rqbit         # 本地开发调试 BT 播放源时的下载内核（发布包已内置，终端用户无需安装）
brew install create-dmg    # 仅本地打包 DMG 时需要（tools/build_dmg.sh）
```

- **cocoapods**：`macos/Podfile` 使用 `use_frameworks!` 管理插件，缺少 `pod` 命令时
  `flutter run -d macos` 会在 pod install 阶段失败。
- **rqbit**：`lib/data/torrent/rqbit_engine.dart` 按优先级查找 `ANIMEKO_RQBIT_PATH` →
  App Bundle 内置 `Contents/Resources/rqbit`（或同目录 `rqbit.exe`）→ 系统 `PATH` / Homebrew 路径，
  启动本地 BT sidecar 进程用于 Mikan / 磁力边下边播，并在应用退出时自动终止子进程与清理临时目录。
  本地 `flutter run` 开发时若未装它，非 BT 在线源仍可正常使用；打包发布产物已内置 `rqbit`，普通用户开箱即用。
- **create-dmg**：只有执行 `tools/build_dmg.sh` 打 DMG 时才需要，日常开发可跳过。

验证环境：

```bash
flutter doctor
flutter devices            # 应能看到 macos (darwin-arm64)
```

## 本地启动

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs   # 生成 *.g.dart，首次必须执行
flutter run -d macos
```

- 真正的入口逻辑在 `lib/app/main.dart`，`lib/main.dart` 只是 `export ... show main` 的转发，
  所以默认的 `flutter run` 就能用。
- 无需任何 `--dart-define` / 环境变量，后端地址与 Bangumi OAuth 均已内置。
- 迭代过程中若持续修改 Riverpod provider、Drift 表或 `@JsonSerializable` 模型，
  另开一个终端跑 watch 模式：

  ```bash
  dart run build_runner watch --delete-conflicting-outputs
  ```

- 目标设备固定为 macOS（`-d macos`）；Web / 移动端未作为开发目标验证。

## 测试与静态检查

仓库配置了 `.github/workflows/ci.yml`，在 Push `main` 与 Pull Request 时自动执行代码生成、格式校验、
`flutter analyze` 与 `flutter test` 回归门禁。本地提交前请执行：

```bash
flutter test                                  # 全量用例
flutter test test/domain/auth/auth_controller_test.dart
flutter test --plain-name "initial state is AuthUnauthenticated"  # 按用例名跑单个测试
flutter analyze                               # 静态检查（lib/ 保持零 error / warning / info）
dart format lib test
```

## 打包与发布

```bash
./scripts/build_macos.sh    # pub get + 代码生成 + flutter build macos --release
                            # 若本机已安装 rqbit（或通过 RQBIT_BIN=/path/to/rqbit 指定），
                            # 会自动打入 AniMeow.app/Contents/Resources/rqbit 并执行 ad-hoc 重签名；
                            # 未安装则打印提示跳过，不中断开发构建。
                            # 产物：build/macos/Build/Products/Release/AniMeow.app

./tools/build_dmg.sh        # 在上一步基础上打 DMG，产物：build/dmg/AniMeow.dmg
```

发布走 `.github/workflows/release.yml`：推送 `v*` tag 或手动触发 `workflow_dispatch`，
会先跑 `flutter analyze` 与 `flutter test` 门禁，随后从 `ikatson/rqbit` 官方 Release 自动拉取对应平台的
`rqbit` 二进制内置到 macOS DMG（`Contents/Resources/rqbit`）与 Windows zip（同目录 `rqbit.exe`），
并连同按 ABI 拆分的 Android APK 一并上传到 GitHub Release。

## 安装（发布版）

前往 [Releases](../../releases) 下载对应平台的安装包（macOS 与 Windows 安装包均已内置 `rqbit`，无需额外安装命令行依赖）。

#### macOS 安装说明（未签名应用）

本应用未经 Apple 公证，从浏览器下载后会被系统标记隔离，首次打开需手动去除：

1. 双击 DMG → 拖 `AniMeow.app` 到「应用程序」文件夹
2. **打开「终端」执行（最可靠）**：
   ```
   sudo xattr -rd com.apple.quarantine /Applications/AniMeow.app
   ```
3. 然后正常双击打开（若仍提示，可再尝试右键点击 app → 打开 → 确认）

> 较新 macOS（Sequoia 等）收紧了「右键打开」绕过，若直接双击提示「已损坏」或「无法验证开发者」，请务必先执行上面的终端命令。

#### 启动时弹窗要求输入「Mac 密码」是怎么回事？

打开应用时，可能会看到系统弹窗：

> **「AniMeow」想要使用你存储在钥匙串「登录」中的机密信息。请输入钥匙串「登录」的密码。**

这是 **macOS 系统级的钥匙串授权弹窗，不是应用在索要你的账号密码**：

- 应用把 Bangumi 登录态（access / refresh token）存在 macOS 钥匙串里，而不是明文配置文件里；
  启动时会在显示界面之前先读取它，用于自动恢复登录状态（见 `lib/app/main.dart` 的
  `restoreSession()` 与 `lib/data/auth/secure_token_storage.dart`）。
- 由于本应用**没有 Apple 开发者签名**（ad-hoc 签名，`CODE_SIGN_IDENTITY = "-"`），
  macOS 无法把这条钥匙串记录稳定地绑定到某个可信的签名身份上，因此每次读取都要你
  手动授权一次。签名过的正式应用不会有这个弹窗。
- 你输入的是 **Mac 登录密码（= 钥匙串「登录」的密码）**，由系统的安全框架校验；
  应用本身拿不到这个密码，也不会上传任何东西。

处理方式：

- 点击「**始终允许**」，之后一般不再提示（更新到新版本或重新构建后，签名变化可能会再问一次）。
- 不想输入也没关系：点「拒绝 / 取消」只是读不到已保存的登录态，应用会以未登录状态启动，
  重新登录 Bangumi 即可，其它功能不受影响。
- 也可以在「钥匙串访问 / 密码」里搜索 `ani_session` 查看或删除这条记录。

#### Windows 安装说明

1. 解压 zip 到任意目录（请保持 `rqbit.exe` 与 `AniMeow.exe` 在同一目录）
2. 双击 `AniMeow.exe` 运行

## 使用提示

- 播放页支持多个数据源与备用线路切换（稀饭动漫 / OmoFun / 嘀哩嘀哩 / AGE动漫 / 樱花动漫 / anime1.me / Mikan），可在「设置 → 片源管理」中一键测速或调整片源启停与顺序。
- 可在「设置 → 播放与片源偏好」中配置默认播放倍速、自动连播、自动点格子、默认 Anime4K 超分档位及 Mikan 自动选源偏好（清晰度 / 字幕语言 / 编码）；播放中也可通过底部栏随时开启置顶小窗（快捷键 `P`）、切换 Anime4K 档位或实时调整字幕样式。

## 目录结构

```
lib/
  app/       入口、生命周期清理、go_router 路由与重定向、主题、依赖注入
  domain/    UseCase / controller 逻辑（Riverpod provider），纯 Dart
  data/      Repository 实现、手写的 dio API client、Drift 数据库、缓存与本地存储封装
  platform/  平台相关胶水代码（浏览器唤起、平台信息）
  ui/        页面与组件，按功能分子目录
test/        与 lib/ 一一对应
scripts/     构建脚本（含内置 rqbit 打包与重签名）
tools/       DMG 打包脚本
docs/        设计文档与实现计划
```

开发约定（状态管理、代码生成、持久化、提交规范等）见 [AGENTS.md](AGENTS.md)。
