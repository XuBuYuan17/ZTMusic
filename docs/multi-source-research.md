# 多音源改造记录

## 现有基础

`music/provider.ts` 已定义元数据 Provider；网易云 Provider 通过 `musicService` 提供搜索、歌词和播放资源。`player/url-resolver.ts` 和播放器已有 URL 回退、取消与预取逻辑；`Song` 同时保留 `providerId`、`sourceId` 和兼容旧界面的字段。本地及 WebDAV 播放也已存在。应在现有结构上扩展，不另建播放器；已有 LX 音源当前只在网页运行时开放设置。

`player/source-match.ts` 提供独立的候选评分基础，`player/audio-sources.ts` 提供按顺序解析、回退和取消的实验性契约；两者目前没有接入播放，也没有持久化映射。自动匹配需要可靠来源、完全一致的标题与歌手、相同版本及接近的时长；测试权重尚未用真实授权数据集校准。简繁转换及人工纠正仍待实现。

## 上游研究（2026-12-01）

- [BBPlayer](https://github.com/bbplayer-app/BBPlayer)，检视提交 `5e058189748d654caca8b97fe16a11edbe33e870`，仓库根目录许可证为 MIT。`apps/mobile/src/app/settings/bilibili-account/qrcode-login.tsx` 管理二维码和轮询状态；`apps/mobile/src/lib/api/bilibili/api.ts` 使用 B 站网页登录二维码端点并处理登录 Cookie。`apps/mobile/src/lib/services/externalPlaylistService.ts` 的现行匹配逻辑逐首搜索，排除黑名单分区与时长相差超过 20 秒的结果，然后选择首个候选；这个策略不能保证原唱与版本一致。它依赖 React Native 平台网络和存储设施，不能直接套用为哲听的跨端授权方案。
- [Bili Music](https://github.com/Jmiao11/bili-music)，检视提交 `4ba24178dd8626fc1322cf38a296b731ecf650a0`，该提交根目录许可证为 MIT。`src-tauri/src/search.rs` 通过 WBI 搜索；`src-tauri/src/guest_playurl.rs` 获取视频分 P 和游客音频资源，使用专门的请求头及媒体探测。当前版本主要是游客路径，并不能证明这些接口已获得哲听所需的平台授权。

WBI 参数置换和测试向量参考 Bili Music 的上述 MIT 代码，版权及许可见 `THIRD_PARTY_NOTICES.md`。MIT 许可不等于 B 站接口和内容授权。Web 端还需独立解决浏览器跨域与会话隔离，不能把用户 Cookie 发给公共代理。B 站账号当前只保存在原生进程内；需要实现受保护的持久化并验证各端会话与退出行为，网易云会话不可被 B 站会话覆盖。
