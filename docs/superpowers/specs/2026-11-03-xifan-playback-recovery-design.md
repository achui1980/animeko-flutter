# 稀饭动漫播放恢复

## 目标与现状

恢复现有稀饭动漫入口的搜索、选集与播放。2026-11-03 实测，当前 Next Supabase key 已失效，搜索和播放解析均返回 HTTP 401 `Unregistered API key`；旧站 `dm1.xfdm.pro` 搜索和选集仍可用。

《葬送的芙莉莲》旧站 ID 44 第 1 集的 `play.xfvod.pro:8088` 线路连接重置；`dl.playxf.top` 的 HLS 播放列表与首个 MPEG-TS 分片可直接获取。这只证明该样本线路可访问，不代表全部资源或完整播放均已验证。

## 方案比较与选择

- **旧站优先（早期草案，已被后续验证取代）**：旧站可访问，但搜不到《FX战士久留美》，不能解决该样本的问题。
- **更新 Next 配置（用户确认实施）**：官网公开客户端已改用 `https://api.xifanacg.com` 和新的 publishable key。实测搜索、播放接口均返回 200；第 1、5 集主线 MP4、备用 HLS 及首分片可读取。直连 RSC 请求可用，现有正则能解析去重后的 5 集。

## 修复设计

1. 搜索与播放接口改用 `https://api.xifanacg.com`，播放路径使用官网当前的 `/functions/v1/issue-web-playback`，移除旧 region 查询参数。
2. 将公开 publishable key 更新为官网前端当前配置 `sb_publishable_OBIVAWACIX6lPXrO98_z24_HcsmalkA`。
3. 保留 Next 优先、旧站回退、RSC 解析及候选线路顺序；不调整播放器或全局代理。
4. 收紧已有测试的接口地址和 key 检查，运行 `flutter analyze`、`flutter test`，并用实际客户端复核样本链路。

## 范围和约束

沿用现有 Flutter、Riverpod 与 Dio 结构，不新增依赖。不更改全局代理策略、不将探测到的单个资源状态视为整个 CDN 的永久状态。本次不承诺修复上游已失效的所有视频文件。

## 验收

搜索与播放请求命中当前 API 域名；使用新公开 key；样本链路可获取剧集和播放候选；静态分析无新增错误、测试通过。应用内完整播放仅在实际执行后才报告通过。
