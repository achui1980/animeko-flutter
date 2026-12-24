# v1.6.0 跨平台 DLNA 投屏与 Android 播放网络适配设计文档

- **日期**：2026-12-24
- **版本目标**：v1.6.0（子项目 2：Windows / Android 播放与跨平台投屏收尾）
- **适用平台**：macOS、Windows、Android、iOS

---

## 1. 背景与目标

v1.6.0 的目标收敛为：**完成自动识别/跳过 OP·ED（已合入 `main`），并确保 Windows 与 Android 能够正常打包、播放与投屏，随后发布 v1.6.0**（不再扩展 Windows 置顶小窗/SMTC 或 Android 原生画中画/MediaSession）。

经代码库审计，当前存在三处关键缺口阻碍 Windows 与 Android 达到「正常打包、播放、投屏」标准：

1. **投屏仅限 macOS AirPlay**：`cast_eligibility.dart` 硬编码 `Platform.isMacOS`，`PlayerTopBar` 与 `CastController` 只对接 macOS 原生 `animeko/airplay_cast` 通道，Windows 与 Android 完全没有投屏能力；同时在 macOS 上也无法向仅支持 DLNA 的国产智能电视、投影仪、电视盒子投屏。
2. **Android 网络权限与明文流受阻**：`android/app/src/main/AndroidManifest.xml` 仅声明 `INTERNET`，未开启 `android:usesCleartextTraffic="true"`（Android 9+ 默认拦截 `http://` 在线番剧 CDN 流以及 `http://192.168.x.x` 局域网 DLNA 控制/代理地址），且缺少 `ACCESS_WIFI_STATE` / `CHANGE_WIFI_MULTICAST_STATE` 与 `WifiManager.MulticastLock`，部分 Android ROM 会丢弃 SSDP 发现报文。
3. **移动端误注册桌面 BT 侧车源**：`lib/domain/media/media_registry.dart` 在所有平台无条件注册依赖桌面 `rqbit` 子进程的 `mikan` 源，Android / iOS 未内置外部可执行进程，点选或聚合后会抛出 `RqbitBinaryNotFoundException` 并在设置页显示不准确的启用源数量。

### 核心目标
- **纯 Dart 跨平台 DLNA 投屏引擎**：零新增 pub 依赖（复用标准库 `RawDatagramSocket`、直连 `HttpClient` 与项目已有的 `xml: ^7.0.1`），实现 SSDP 局域网渲染器发现与 UPnP `AVTransport:1` SOAP 播放/暂停/进度跳转/停止/1s 状态轮询。
- **统一投屏入口与双后端状态机**：全平台播放器顶栏统一提供 `投屏` 胶囊按钮，点击打开 `CastDeviceSheet` 设备面板；Windows / Android 展示局域网 DLNA 设备列表，macOS 同一面板顶部提供「系统隔空播放 (AirPlay)」入口并在下方展示局域网 DLNA 设备列表。
- **100% 复用既有投屏链路**：`CastController` 统一桥接 AirPlay 与 DLNA 事件流，使 `LanCastProxyServer`（本地缓存文件、`anime1` Cookie 流、HLS `.m3u8` 重写、桌面端 `rqbit` BT 流代理）、`CastPlaceholder`、投屏期间 OP/ED 跳过、85% 自动同步 Bangumi 看过状态、换集无缝续投、结束投屏回落本地续播开箱即用。
- **Android 播放与网络配置补齐**：开启明文 HTTP 支持、Wi-Fi 组播锁通道，并在移动端过滤仅限桌面端的 `mikan` BT 片源。

### 明确不在本子项目范围内（Non-goals）
- Windows 原生无边框置顶小窗与 SMTC 系统媒体控制。
- Android 原生画中画（PiP）与后台锁屏 `MediaSession`。
- Chromecast（Google Cast 私有 TLS 协议）——国内电视/投影仪生态以 DLNA + AirPlay 为绝对主流。

---

## 2. 总体分层架构

严格遵循仓库 `data -> domain -> ui` 分层规范（`lib/domain/` 保持纯 Dart，零 `package:flutter` 导入）：

```
lib/
  data/
    play/
      android_multicast_channel.dart   [新增] MethodChannel('animeko/android_multicast') 封装，非 Android 静默无操作
      dlna_models.dart                 [新增] DlnaDevice 等纯数据模型与时间格式解析工具
      dlna_discovery_service.dart      [新增] SSDP M-SEARCH 组播发现 + DIRECT HttpClient 拉取 UPnP 设备描述 XML
      dlna_cast_engine.dart            [新增] UPnP AVTransport:1 SOAP 控制 + DIDL-Lite 元数据降级 + 1s 轮询 -> CastEvent 流
      airplay_cast_channel.dart        [保留] macOS 原生 AirPlay 桥接
    settings/
      media_source_preferences_storage.dart [修改] 提供按平台过滤桌面专属 BT 源的目录辅助函数
  domain/
    media/
      media_registry.dart              [修改] 依据 platformInfoProvider 在 Android/iOS 排除 mikan 源
    play/
      cast_eligibility.dart            [修改] 移除 macOS 硬限制，全平台开放直连源与局域网代理源投屏判定
      cast_state.dart                  [修改] 新增 CastBackend { airPlay, dlna } 字段
      cast_controller.dart             [修改] 同时订阅 AirPlay 与 DLNA 事件流，统一转发 play/pause/seek/stop/startCast 指令并保证双后端互斥
  ui/
    player/
      cast_top_bar_button.dart         [新增] 全平台纯 Flutter 顶栏投屏胶囊按钮（空闲「投屏」/ 活跃「投屏中 · 设备名」）
      cast_device_sheet.dart           [新增] 统一投屏设备面板（macOS 顶部挂载 AirPlayButton + 全平台 DLNA 扫描列表与断开控制）
      airplay_button.dart              [保留/微调] 在 CastDeviceSheet 内挂载 macOS 原生 AVRoutePickerView 透明覆盖层，面板销毁自动隐藏
      cast_placeholder.dart            [修改] DLNA 模式下新增「结束投屏」快捷按钮，文案适配跨平台
      player_top_bar.dart              [修改] 顶栏右上角改为 CastTopBarButton（点击触发 onOpenCastSheet），跨平台展示不可投屏提示
      player_screen.dart               [修改] 投屏控制指令全部走 CastController 统一接口，移除对 AirPlayCastChannel 的直接硬耦合
    settings/
      media_source_management_sheet.dart [修改] 使用按当前平台过滤后的片源目录
      settings_screen.dart             [修改] 已启用片源统计按当前平台可用片源计算
android/
  app/src/main/AndroidManifest.xml     [修改] 开启 usesCleartextTraffic="true"，添加 ACCESS_WIFI_STATE / CHANGE_WIFI_MULTICAST_STATE
  app/src/main/kotlin/.../MainActivity.kt [修改] 注册 animeko/android_multicast MethodChannel 管理 WifiManager.MulticastLock
```

---

## 3. 协议与数据层详细设计

### 3.1 `DlnaDevice` 与时间格式工具（`lib/data/play/dlna_models.dart`）

```dart
class DlnaDevice {
  const DlnaDevice({
    required this.usn,
    required this.friendlyName,
    required this.location,
    required this.avTransportControlUrl,
    this.modelName,
  });

  /// UPnP Unique Service Name（优先取根设备 udn，缺失时回退 avTransportControlUrl）
  final String usn;
  final String friendlyName;
  final Uri location;
  final Uri avTransportControlUrl;
  final String? modelName;
}
```

- **时间格式化与解析**：
  - `formatDlnaDuration(int milliseconds)`：输出标准 `HH:MM:SS`（例如 `90500ms` -> `00:01:30`，负数钳制为 `00:00:00`）。
  - `parseDlnaDurationMs(String? raw)`：解析 `H+:MM:SS` 或 `H+:MM:SS.frac`（忽略 `NOT_IMPLEMENTED`、空串、全零非法串），返回毫秒 `int?`。
- **局域网地址安全校验 `isPrivateLanIPv4(String host)`**：
  - 仅放行 `10.0.0.0/8`、`172.16.0.0/12`、`192.168.0.0/16`、`169.254.0.0/16` 以及测试回环 `127.0.0.0/8`（防止恶意或异常 SSDP 报文诱导客户端请求公网地址）。

### 3.2 `DlnaDiscoveryService`（SSDP 发现与 UPnP 描述解析）

1. **组播锁保护**：
   - 开始扫描前调用 `AndroidMulticastChannel.acquire()`（非 Android 或通道不存在时捕获 `MissingPluginException` 静默忽略）；扫描流取消或结束时在 `finally` 中调用 `AndroidMulticastChannel.release()`。
2. **SSDP M-SEARCH 探测**：
   - 绑定 `RawDatagramSocket.bind(InternetAddress.anyIPv4, 0, reuseAddress: true)`。
   - 向 `239.255.255.250:1900` 发送两个搜索目标的 `M-SEARCH` 报文（启动立即发 1 轮，`800ms` 后重发 1 轮对抗 Wi-Fi UDP 丢包）：
     - `ST: urn:schemas-upnp-org:service:AVTransport:1`
     - `ST: urn:schemas-upnp-org:device:MediaRenderer:1`
   - 默认总扫描窗口 `timeout = const Duration(seconds: 4)`。
3. **响应解析与设备描述拉取**：
   - 从 UDP 报文不区分大小写提取 `LOCATION` 与 `USN` 头；校验证书协议为 `http`/`https` 且 `isPrivateLanIPv4(uri.host)` 为真。
   - 对每个不重复的 `LOCATION` URL，使用强制直连 `HttpClient()..findProxy = (_) => 'DIRECT'..connectionTimeout = const Duration(seconds: 3)` 发起 GET，响应体上限 `512 KB`。
   - 使用 `XmlDocument.parse` 解析 UPnP Device Description（兼容命名空间，按 `localName` 匹配）：
     - 递归查找包含 `serviceType` 前缀为 `urn:schemas-upnp-org:service:AVTransport:` 的 `<device>` 节点（兼容嵌入式子设备 `deviceList`）；
     - 读取 `<friendlyName>`（去空白，空时回退 `<modelName>` 或 `uri.host`）、`<UDN>`、`<modelName>` 以及 `AVTransport` 服务的 `<controlURL>`；
     - 基于 `<URLBase>`（若存在）或 `location` 通过 `baseUri.resolve(controlUrl)` 解析出绝对 `avTransportControlUrl`。
   - 以 `avTransportControlUrl.toString()` 去重，发现一台立即通过 `Stream<List<DlnaDevice>> discover({Duration timeout})` 推送最新排序列表（按 `friendlyName` 升序）。

### 3.3 `DlnaCastEngine`（SOAP `AVTransport:1` 控制与状态轮询）

`DlnaCastEngine` 暴露与 `AirPlayCastChannel` 对称的控制方法与广播 `Stream<CastEvent> get events`：

1. **SOAP 请求规范**：
   - `POST <avTransportControlUrl>`
   - Headers：
     - `Content-Type: text/xml; charset="utf-8"`
     - `SOAPAction: "urn:schemas-upnp-org:service:AVTransport:1#<ActionName>"`
   - 使用 `HttpClient()..findProxy = (_) => 'DIRECT'`，单次请求超时 `5s`。若 HTTP 状态码非 2xx，解析 `<UPnPError><errorCode>` 抛出 `DlnaSoapException(action, statusCode, errorCode)`。

2. **启动投屏序列 `startCast({required DlnaDevice device, required String url, required String title, required int positionMs})`**：
   - 递增内部 `_sessionId`，取消旧轮询定时器；若此前连接在另一台 DLNA 设备上，最佳努力向旧设备异步发一次 `Stop`（不阻塞新会话）。
   - **Step 1**：最佳努力发送 `Stop(InstanceID=0)`（忽略 `DlnaSoapException`，部分电视在 `NO_MEDIA_PRESENT` 状态调用 `Stop` 返回 500/701）。
   - **Step 2**：发送 `SetAVTransportURI(InstanceID=0, CurrentURI=escapedUrl, CurrentURIMetaData=escapedDidlXml)`：
     - `DIDL-Lite` 包含 `<dc:title>`（XML 转义后的番剧+集标题）、`<upnp:class>object.item.videoItem</upnp:class>` 与 `<res protocolInfo="http-get:*:video/*:*">escapedUrl</res>`（若 URL 路径以 `.m3u8` 结尾则使用 `application/vnd.apple.mpegurl`，`.mp4` 使用 `video/mp4`，其余兜底 `video/*`）。
     - **兼容性降级**：若 `SetAVTransportURI` 抛出 `DlnaSoapException`，立即使用空的 `<CurrentURIMetaData></CurrentURIMetaData>` 重试一次（兼容拒绝自定义 DIDL-Lite 字段的老款电视）。
   - **Step 3**：发送 `Play(InstanceID=0, Speed="1")`。
   - **Step 4**：若先前非同一设备激活态，发出 `CastEvent(type: CastEventType.activated, deviceName: device.friendlyName)`；记录待跳转进度 `_pendingInitialSeekMs = positionMs > 1000 ? positionMs : null`。
   - 若 Step 2（含降级重试）或 Step 3 失败，发出 `CastEvent(type: CastEventType.failed, reason: 'DLNA 投屏失败：...')`。

3. **1 秒状态轮询与完播/断连判定**：
   - 每 `1s` 顺序执行 `GetTransportInfo` 与 `GetPositionInfo`（若 `_sessionId` 已变化则丢弃结果）：
     - 解析 `CurrentTransportState`：`PLAYING` -> `isPlaying = true`；`PAUSED_PLAYBACK` / `PAUSED` -> `isPlaying = false`；`TRANSITIONING` -> 保持上一次 `isPlaying`。
     - 解析 `RelTime` -> `positionMs`，`TrackDuration` -> `durationMs`；当 `positionMs > 0` 时更新 `_lastKnownPositionMs = positionMs`。
     - **首次起播跳转**：一旦收到 `CurrentTransportState == 'PLAYING'`（或轮询满 2 次仍处于播放流程）且 `_pendingInitialSeekMs != null`，取走 `_pendingInitialSeekMs` 发送一次 `Seek(InstanceID=0, Unit="REL_TIME", Target=formatDlnaDuration(ms))`。
     - 发出 `CastEvent(type: CastEventType.progress, positionMs: ..., durationMs: ..., isPlaying: ...)`。
     - **自然完播衔接**：若本轮会话曾进入过 `PLAYING` 且 `durationMs > 0` 且此前最高进度已达 `durationMs - 5000` 以上，当 `CurrentTransportState == 'STOPPED'` 时发出一次 `positionMs = durationMs` 的 `progress` 事件，使 `PlayerScreen` 与本地完播一致触发自动下一集或停留片尾。
     - **异常断连容错**：单次轮询网络错误累加 `_consecutivePollFailures`；成功一次即清零；连续 `5` 次失败则停止轮询并发出 `CastEvent(type: CastEventType.failed, reason: '与投屏设备失去连接')`。

4. **播放控制方法**：
   - `play()` -> SOAP `Play(InstanceID=0, Speed="1")`
   - `pause()` -> SOAP `Pause(InstanceID=0)`
   - `seek(int positionMs)` -> 更新 `_lastKnownPositionMs = positionMs`，发送 SOAP `Seek(InstanceID=0, Unit="REL_TIME", Target=formatDlnaDuration(positionMs))`
   - `stop()` -> 取消轮询，最佳努力发送 SOAP `Stop(InstanceID=0)`（2s 超时），并发出 `CastEvent(type: CastEventType.deactivated, lastPositionMs: _lastKnownPositionMs)`。

---

## 4. 领域层与双后端协调（`lib/domain/`）

### 4.1 `CastState` 与 `CastController`

- `CastBackend` 枚举：`enum CastBackend { airPlay, dlna }`。
- `CastState` 增加 `final CastBackend? backend;`（`status == CastStatus.casting` 时非空，`idle` / `failed` 时为 `null`）。
- `CastController` 同时监听 `airPlayCastChannelProvider.events` 与 `dlnaCastEngineProvider.events`：
  - **AirPlay 事件处理**：
    - 收到 AirPlay `activated` 时：若当前活跃后端为 `CastBackend.dlna`，先静默终止 DLNA 会话（不向 UI 发出 `deactivated` 回落事件），再切换 `state` 为 `CastState(status: CastStatus.casting, backend: CastBackend.airPlay, ...)`。
    - 忽略非当前活跃后端发来的陈旧 `progress` / `deactivated` 事件。
  - **DLNA 启动与换集续投**：
    - `Future<void> startDlnaCast({required DlnaDevice device, required String url, required String title, required int positionMs})`：若当前 `state.backend == CastBackend.airPlay`，最佳努力清理 AirPlay 预热项；随后调用 `dlnaEngine.startCast(...)`。
    - `Future<void> startCastOnActiveBackend({required String url, required Map<String, String> headers, required String title, required int positionMs})`：
      - 若活跃后端为 `airPlay`，转发至 `airPlayChannel.startCast(...)`；
      - 若活跃后端为 `dlna` 且记录有当前 `_activeDlnaDevice`，转发至 `dlnaEngine.startCast(device: _activeDlnaDevice!, url: url, title: title, positionMs: positionMs)`（实现 DLNA 换集无缝续投）。
  - **统一远端控制**：`play()`、`pause()`、`seek(int positionMs)`、`stop()` 根据 `state.backend` 路由到对应后端。

### 4.2 全平台投屏资格与移动端片源过滤

- **`cast_eligibility.dart`**：
  - `isCastable(MediaPlaybackSource source, {bool lanProxyAvailable = true})` 与 `selectCastableSource(...)` 默认在所有平台生效（移除 `Platform.isMacOS` 门槛）。
- **`media_registry.dart` & `media_source_preferences_storage.dart`**：
  - 新增纯函数 `bool supportsDesktopTorrentSidecar(String os) => os == 'macos' || os == 'windows' || os == 'linux';` 与 `List<MediaSourceDescriptor> mediaSourceCatalogForOs(String os)`。
  - `allMediaSources(Ref ref)` 通过 `ref.watch(platformInfoProvider).os` 判断：桌面端保留全部 7 个片源，移动端（`android`、`ios`）排除 `mikan`，其余 6 个在线流媒体源保持原优先级顺序。

---

## 5. UI 交互与 Android 原生配置

### 5.1 顶栏 `CastTopBarButton` 与 `CastDeviceSheet`

- **`CastTopBarButton`（`Key('cast-top-bar-button')`）**：
  - 替代原先仅支持 macOS 的顶栏 `AirPlayButton`；
  - 空闲态展示 `Icons.cast_rounded` + `投屏`；投屏态展示高亮蓝胶囊 `Icons.cast_connected_rounded` + `投屏中 · <deviceName>`；
  - 点击回调 `onTap` 在 `PlayerScreen` 中打开模态底部面板 `CastDeviceSheet`（打开期间设置 `_modalSheetOpen = true`，暂停控制栏自动隐藏计时器）。
- **`CastDeviceSheet`**：
  - 顶部标题栏：`投屏设备` + 右侧扫描旋转指示器 / `重新扫描` 按钮（`Key('dlna-rescan-button')`）。
  - **macOS 专属区块（`showAirPlaySection` 默认 `Platform.isMacOS`）**：
    - 展示「系统隔空播放 (AirPlay)」卡片，右侧嵌入 `AirPlayButton(visible: _sheetSettled, isCasting: castState.backend == CastBackend.airPlay, deviceName: ...)`；
    - 等待面板入场动画结束（`ModalRoute.of(context)?.animation` 完成或首帧后 `300ms` 兜底）再将 `_sheetSettled` 置为 `true`，确保上报给 `AirPlayButtonOverlay.swift` 的全局坐标是面板静止后的精确位置，不再随弹起动画抖动；面板关闭 `dispose()` 时自动 `setButtonVisible(false)`。
  - **局域网设备（DLNA）区块**：
    - 打开即订阅 `dlnaDiscoveryService.discover()`；
    - 列表项展示设备图标、`device.friendlyName`、副标题（`modelName` 或 `location.host`）；
    - 若当前正通过 DLNA 投屏至该设备，右侧显示 `断开` 按钮（`Key('dlna-disconnect-button')`，点击调用 `castController.stop()` 并关闭面板）；
    - 点击任意其他 DLNA 设备：解析当前可投屏片源 URL（直连或注册 `LanCastProxyServer`），暂停本地播放器并调用 `castController.startDlnaCast(...)`，随后关闭面板。
    - 扫描结束仍为空列表时显示：「未发现局域网 DLNA 设备 · 请确认手机/电脑与电视连接同一 Wi-Fi，并已在电视端开启 DLNA/UPnP 投屏功能」。
- **`CastPlaceholder`**：
  - 新增可选回调 `final VoidCallback? onDisconnect;`；
  - 当 `castState.backend == CastBackend.dlna` 时传入 `() => ref.read(castControllerProvider.notifier).stop()`，在「选集 / 换源」按钮旁展示 **「结束投屏」** 按钮（`Key('cast-disconnect-button')`）；
  - 副标题文案更新为通用的 `'点击右上角「投屏中」胶囊可切换设备或结束投屏'`。

### 5.2 Android 清单与组播锁通道

1. **`android/app/src/main/AndroidManifest.xml`**：
   - 新增权限：
     - `<uses-permission android:name="android.permission.ACCESS_WIFI_STATE"/>`
     - `<uses-permission android:name="android.permission.CHANGE_WIFI_MULTICAST_STATE"/>`
   - `<application>` 增加 `android:usesCleartextTraffic="true"`。
2. **`android/app/src/main/kotlin/org/openani/animeko_flutter/MainActivity.kt`**：
   - 覆写 `configureFlutterEngine(flutterEngine)`，注册 `MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "animeko/android_multicast")`：
     - `"acquire"`：懒创建 `wifiManager.createMulticastLock("animeko_dlna_ssdp").apply { setReferenceCounted(false) }` 并调用 `acquire()`；
     - `"release"`：若 `isHeld` 为真则调用 `release()`；
   - 覆写 `onDestroy()`：兜底释放未释放的 `multicastLock`。

---

## 6. 失败降级与边界场景

| 场景 | 处理策略 |
|---|---|
| 用户开启了全局/应用内 HTTP 代理 | `DlnaDiscoveryService`、`DlnaCastEngine` 与 `LanCastProxyServer` 均显式设置 `findProxy = (_) => 'DIRECT'`，局域网 UDP/HTTP 直连不受代理影响 |
| 番剧标题含 `&`、`<`、`"` 等特殊字符 | DIDL-Lite 元数据与外层 SOAP `CurrentURIMetaData` 执行严格双重 XML 转义；若电视仍拒绝元数据则自动以空 `CurrentURIMetaData` 重试 |
| 电视在空闲态收到 `Stop` 返回 SOAP 500/701 | 启动前预清理 `Stop` 捕获并忽略 SOAP 错误，继续执行 `SetAVTransportURI` |
| 本地缓存剧集 / `anime1` Cookie 源 / 桌面端 BT 源投屏 | 自动通过既有 `LanCastProxyServer` 暴露 `http://<本机局域网IP>:<随机端口>/session/<token>/...`（支持 Range 拖动），将代理 URL 交给电视拉流 |
| 未连接局域网（仅蜂窝网络或无私有 IPv4） | `LanCastProxyServer` 返回 `null` 时对需要代理的片源给出清晰 SnackBar 提示；直连 CDN 源若无可投屏局域网设备则在面板给出同一 Wi-Fi 引导 |
| 投屏中途切换上下集或手动点击「跳过片头/片尾」 | `PlayerScreen` 统一调用 `CastController.startCastOnActiveBackend` / `CastController.seek`，在电视端无缝切集或跳转进度 |
| 退出 `PlayerScreen` 页面时仍在 DLNA 投屏 | 若为 DLNA 活跃会话，可在返回前保持 `CastController`（`keepAlive`）或用户主动点「结束投屏」；重新进入新集时自动接续投屏 |

---

## 7. 测试与验收标准

1. **协议与数据层单测**：
   - `test/data/play/dlna_discovery_service_test.dart`：本地回环 UDP Socket 模拟 SSDP 响应 + 本地 `HttpServer` 提供 UPnP XML，覆盖设备解析、相对 `controlURL` 拼接、重复报文去重、非私有 IP 过滤、组播锁获取与超时释放。
   - `test/data/play/dlna_cast_engine_test.dart`：本地 `HttpServer` 模拟 `AVTransport:1` SOAP 服务端，覆盖 `SetAVTransportURI`（含特殊字符转义与空 DIDL 降级重试）、`Play`、起播 `Seek`、1s 轮询 `progress`、完播推进、`Pause`、`Stop` 回传 `lastPositionMs`、连续 5 次轮询失败转 `failed`。
   - `test/data/play/android_multicast_channel_test.dart`：验证 `MethodChannel` 调用与 `MissingPluginException` 静默容错。
2. **领域层单测**：
   - `test/domain/play/cast_eligibility_test.dart`：验证全平台可投屏判定与候选源优选逻辑。
   - `test/domain/play/cast_controller_test.dart`：验证 AirPlay 与 DLNA 事件流驱动、远端指令路由、双后端切换互斥保护、换集续投。
   - `test/domain/media/media_registry_test.dart`：验证桌面端包含 `mikan`（7 源），Android/iOS 自动排除 `mikan`（6 源）。
3. **Widget 与集成测试**：
   - `test/ui/player/cast_device_sheet_test.dart`：验证扫描中/发现设备/空列表状态、macOS 显示 AirPlay 区块、Windows/Android 隐藏 AirPlay 区块、点击设备发起投屏、点击断开结束投屏。
   - `test/ui/player/cast_placeholder_test.dart` & `test/ui/player/player_top_bar_test.dart` & `test/ui/player/player_screen_test.dart`：验证顶栏 `投屏` 按钮、DLNA 投屏起播、进度与 OP/ED 跳过联动、「结束投屏」恢复本地续播。
4. **全仓库门禁**：
   - `./scripts/check_version_sync.sh`、`dart format`、`flutter analyze`（零问题）、`flutter test` 全绿通过；Android Gradle 配置在本地 `./android/gradlew` 校验通过。
