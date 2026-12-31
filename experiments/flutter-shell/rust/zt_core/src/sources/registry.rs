//! 多音源注册表：并发聚合搜索、单源故障隔离、灰歌回退换源。
//!
//! 两条硬要求：
//! - **单源超时/风控失败不得影响其他源**，所以每个源的结果与错误都单独保留。
//! - 回退换源必须同时满足"归一化标题一致 + 归一化艺人一致 + 时长差 ≤ 3s"，
//!   只靠标题会把同名翻唱互相串起来。

use std::sync::Arc;
use std::time::Duration;

use crate::sources::normalize::{same_track, TrackMetaLike};
use crate::sources::provider::MusicSourceProvider;
use crate::sources::types::{
    LyricPayload, MultiSearch, PlaylistPage, PlaylistRef, ProviderInfo, ResolvedStream,
    SearchQuery, SourceError, SourceKind, SourceOutcome, SourceStatus, StreamRequest, TrackMeta,
};

/// 单个音源一次调用的时间预算。超时后该源记为 `Timeout`，其余源照常返回。
pub const DEFAULT_SOURCE_BUDGET: Duration = Duration::from_millis(4000);

pub struct Registry {
    providers: Vec<Arc<dyn MusicSourceProvider>>,
}

impl Registry {
    pub fn new(providers: Vec<Arc<dyn MusicSourceProvider>>) -> Self {
        Registry { providers }
    }

    fn enabled(&self) -> impl Iterator<Item = Arc<dyn MusicSourceProvider>> + '_ {
        self.providers.iter().filter(|p| p.is_enabled()).cloned()
    }

    fn provider_for(&self, kind: SourceKind) -> Option<Arc<dyn MusicSourceProvider>> {
        self.providers
            .iter()
            .find(|p| p.kind() == kind && p.is_enabled())
            .cloned()
    }

    /// 按音源 id 查找已注册且已启用的 Provider；未注册或已禁用都返回 `None`
    /// （原 `provider_for` 的公开形态）。
    pub fn provider(&self, kind: SourceKind) -> Option<Arc<dyn MusicSourceProvider>> {
        self.provider_for(kind)
    }

    /// 默认 Provider：按注册顺序取第一个已启用的音源。注册表为空或全部禁用时为 `None`。
    pub fn default_provider(&self) -> Option<Arc<dyn MusicSourceProvider>> {
        self.providers.iter().find(|p| p.is_enabled()).cloned()
    }

    /// 注册状态（含被禁用的源），顺序与注册顺序一致。
    pub fn status(&self) -> Vec<SourceStatus> {
        self.providers
            .iter()
            .map(|p| SourceStatus {
                kind: p.kind(),
                enabled: p.is_enabled(),
            })
            .collect()
    }

    /// 逐个列举音源的启用状态与能力面。`status` 的超集，供 `list_providers` 使用。
    pub fn capabilities(&self) -> Vec<ProviderInfo> {
        self.providers
            .iter()
            .map(|p| ProviderInfo {
                kind: p.kind(),
                enabled: p.is_enabled(),
                capabilities: p.capabilities(),
            })
            .collect()
    }

    /// 并发向所有已启用音源发起搜索。返回顺序与注册顺序一致，便于前端稳定渲染。
    pub async fn search_all(&self, keyword: &str, limit: u32, budget: Duration) -> MultiSearch {
        let tasks: Vec<_> = self
            .enabled()
            .map(|provider| {
                let query = SearchQuery {
                    keyword: keyword.to_string(),
                    limit,
                };
                async move {
                    let kind = provider.kind();
                    let outcome = match tokio::time::timeout(budget, provider.search(query)).await {
                        Ok(Ok(page)) => SourceOutcome {
                            kind,
                            tracks: page.tracks,
                            error: None,
                        },
                        Ok(Err(error)) => SourceOutcome {
                            kind,
                            tracks: Vec::new(),
                            error: Some(error),
                        },
                        Err(_) => SourceOutcome {
                            kind,
                            tracks: Vec::new(),
                            error: Some(SourceError::Timeout),
                        },
                    };
                    outcome
                }
            })
            .collect();

        MultiSearch {
            outcomes: futures_util::future::join_all(tasks).await,
        }
    }

    /// 取流；原源失败且允许换源时，按归一化匹配从其他源找备选。
    /// 成功返回里带 `actual_source` / `switched`，供前端提示"已为你切换到 X"。
    pub async fn resolve_stream_with_fallback(
        &self,
        req: &StreamRequest,
        budget: Duration,
    ) -> Result<ResolvedStream, SourceError> {
        let requested = req.track.source;
        // None 表示该源压根没注册：这属于"必须换源"而不是"换源也没用"，
        // 若统一按 Unsupported 处理会把回退短路掉（测试 unregistered_primary_still_falls_back 抓到过）。
        let mut primary_error: Option<SourceError> = None;

        if let Some(provider) = self.provider_for(requested) {
            primary_error = Some(
                match tokio::time::timeout(
                    budget,
                    provider.get_stream_url(&req.track.track_uid, &req.quality),
                )
                .await
                {
                    Ok(Ok(stream)) => {
                        return Ok(ResolvedStream {
                            stream,
                            requested_source: requested,
                            actual_source: requested,
                            switched: false,
                        })
                    }
                    Ok(Err(error)) => error,
                    Err(_) => SourceError::Timeout,
                },
            );
        }

        if !req.allow_switch {
            return Err(primary_error.unwrap_or(SourceError::Unsupported("source not registered")));
        }
        match primary_error {
            Some(error) if error.is_switchable() => {}
            Some(error) => return Err(error),
            None => {}
        }

        let candidates = self.find_candidates(&req.track, budget).await;
        if candidates.is_empty() {
            return Err(SourceError::Exhausted);
        }

        let mut last_error = SourceError::Exhausted;
        for candidate in candidates {
            let Some(provider) = self.provider_for(candidate.source) else {
                continue;
            };
            match tokio::time::timeout(
                budget,
                provider.get_stream_url(&candidate.track_uid, &req.quality),
            )
            .await
            {
                Ok(Ok(stream)) => {
                    return Ok(ResolvedStream {
                        stream,
                        requested_source: requested,
                        actual_source: candidate.source,
                        switched: true,
                    })
                }
                Ok(Err(error)) => last_error = error,
                Err(_) => last_error = SourceError::Timeout,
            }
        }
        Err(last_error)
    }

    /// 在其他已启用音源里找与目标同曲的候选，按时长差升序返回。
    async fn find_candidates(&self, want: &TrackMeta, budget: Duration) -> Vec<TrackMeta> {
        let query = SearchQuery {
            keyword: candidate_query(want),
            limit: 10,
        };
        let tasks: Vec<_> = self
            .enabled()
            .filter(|p| p.kind() != want.source)
            .map(|provider| {
                let query = query.clone();
                async move {
                    let kind = provider.kind();
                    let result = match tokio::time::timeout(budget, provider.search(query)).await {
                        Ok(result) => result,
                        Err(_) => Err(SourceError::Timeout),
                    };
                    (kind, result)
                }
            })
            .collect();

        let wanted = TrackMetaLike::from(want);
        let mut found: Vec<(TrackMeta, i64)> = Vec::new();
        for (kind, result) in futures_util::future::join_all(tasks).await {
            let Ok(page) = result else { continue };
            for track in page.tracks {
                // 只接受确实属于该源的条目，防止 Provider 串号
                if track.source != kind {
                    continue;
                }
                if same_track(&wanted, &TrackMetaLike::from(&track)) {
                    // 必须先算差值：写成 (track, ...track.duration_ms) 会把 track 先移入元组再读字段
                    let delta = (track.duration_ms - want.duration_ms).abs();
                    found.push((track, delta));
                }
            }
        }
        found.sort_by_key(|(_, delta)| *delta);

        let mut seen = std::collections::HashSet::new();
        found
            .into_iter()
            .map(|(track, _)| track)
            .filter(|t| seen.insert(t.track_uid.clone()))
            .collect()
    }
}

pub fn candidate_query(track: &TrackMeta) -> String {
    match track.artists.first() {
        Some(artist) if !artist.is_empty() => format!("{} {}", track.title, artist),
        _ => track.title.clone(),
    }
}

/// 便于上层在只关心歌词时统一走注册表。
impl Registry {
    pub async fn get_lyrics(
        &self,
        track_uid: &str,
        budget: Duration,
    ) -> Result<LyricPayload, SourceError> {
        let kind = crate::db::parse_track_uid(track_uid)
            .and_then(|(source, _)| SourceKind::from_prefix(source.as_str()))
            .ok_or(SourceError::Parse("bad track_uid".into()))?;
        let provider = self
            .provider_for(kind)
            .ok_or(SourceError::Unsupported("source not registered"))?;
        tokio::time::timeout(budget, provider.get_lyrics(track_uid))
            .await
            .map_err(|_| SourceError::Timeout)?
    }

    pub async fn get_playlist(
        &self,
        playlist: PlaylistRef,
        budget: Duration,
    ) -> Result<PlaylistPage, SourceError> {
        let provider = self
            .provider_for(playlist.source)
            .ok_or(SourceError::Unsupported("source not registered"))?;
        tokio::time::timeout(budget, provider.get_playlist(playlist))
            .await
            .map_err(|_| SourceError::Timeout)?
    }

    /// 跨源同曲候选，供歌词引擎的第 4 级使用。判定与取流回退完全同一套
    /// （归一化标题 + 归一化艺人 + 时长差 ≤ 3s），按时长差升序，不重复取流路径。
    pub async fn candidates_for(&self, want: &TrackMeta, budget: Duration) -> Vec<TrackMeta> {
        self.find_candidates(want, budget).await
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    // 只有测试里的 Mock 实现契约时才用到，放顶层会让非 test 构建报 unused import
    use crate::sources::provider::BoxFuture;
    use crate::sources::types::{SearchPage, SourceCapabilities, StreamInfo};
    use std::sync::Mutex;

    /// 测试里不引 `#[tokio::test]`：tokio 的 `macros` feature 不在 zt_core 的依赖面里，
    /// 这里用现有 `rt` + `time` 手搭一个 current-thread runtime。
    fn block_on<F: std::future::Future>(future: F) -> F::Output {
        tokio::runtime::Builder::new_current_thread()
            .enable_time()
            .build()
            .expect("test runtime")
            .block_on(future)
    }

    #[derive(Clone)]
    struct Mock {
        kind: SourceKind,
        enabled: bool,
        delay: Option<Duration>,
        search: Result<Vec<TrackMeta>, SourceError>,
        stream: Result<StreamInfo, SourceError>,
        stream_attempts: Arc<Mutex<Vec<String>>>,
    }

    fn track(
        kind: SourceKind,
        id: &str,
        title: &str,
        artists: &[&str],
        duration_ms: i64,
    ) -> TrackMeta {
        TrackMeta {
            track_uid: crate::db::build_track_uid(
                match kind {
                    SourceKind::Netease => crate::db::TrackSource::Netease,
                    SourceKind::Qq => crate::db::TrackSource::Qq,
                    SourceKind::Kuwo => crate::db::TrackSource::Kuwo,
                    SourceKind::Bilibili => crate::db::TrackSource::Bilibili,
                    SourceKind::Local => crate::db::TrackSource::Local,
                    SourceKind::WebDav => crate::db::TrackSource::WebDav,
                },
                id,
            ),
            source: kind,
            source_id: id.to_string(),
            title: title.to_string(),
            artists: artists.iter().map(|a| a.to_string()).collect(),
            album: String::new(),
            duration_ms,
            cover_url: String::new(),
        }
    }

    fn ok_stream(uid: &str) -> StreamInfo {
        StreamInfo {
            track_uid: uid.to_string(),
            url: format!("https://cdn.example/{uid}.mp3"),
            quality: "higher".into(),
            format: "mp3".into(),
            headers: vec![("Referer".into(), "https://example.com".into())],
            expires_at_ms: 0,
        }
    }

    impl Mock {
        fn new(kind: SourceKind) -> Self {
            Mock {
                kind,
                enabled: true,
                delay: None,
                search: Ok(vec![]),
                stream: Err(SourceError::Unsupported("stream")),
                stream_attempts: Arc::new(Mutex::new(Vec::new())),
            }
        }
    }

    impl MusicSourceProvider for Mock {
        fn kind(&self) -> SourceKind {
            self.kind
        }
        fn is_enabled(&self) -> bool {
            self.enabled
        }
        fn search(&self, _query: SearchQuery) -> BoxFuture<'_, Result<SearchPage, SourceError>> {
            let delay = self.delay;
            let result = self.search.clone();
            Box::pin(async move {
                if let Some(d) = delay {
                    tokio::time::sleep(d).await;
                }
                result.map(|tracks| SearchPage { tracks })
            })
        }
        fn get_stream_url(
            &self,
            track_uid: &str,
            _quality: &str,
        ) -> BoxFuture<'_, Result<StreamInfo, SourceError>> {
            self.stream_attempts
                .lock()
                .unwrap()
                .push(track_uid.to_string());
            let delay = self.delay;
            let result = self.stream.clone();
            Box::pin(async move {
                if let Some(d) = delay {
                    tokio::time::sleep(d).await;
                }
                result
            })
        }
        fn get_lyrics(&self, track_uid: &str) -> BoxFuture<'_, Result<LyricPayload, SourceError>> {
            let uid = track_uid.to_string();
            Box::pin(async move {
                Ok(LyricPayload {
                    track_uid: uid,
                    lrc: "[00:01.00]行".into(),
                    translation: None,
                    source_kind: "mock".into(),
                })
            })
        }
        fn get_playlist(
            &self,
            _p: PlaylistRef,
        ) -> BoxFuture<'_, Result<PlaylistPage, SourceError>> {
            Box::pin(async { Err(SourceError::Unsupported("playlist")) })
        }
    }

    fn registry(providers: Vec<Mock>) -> Registry {
        Registry::new(
            providers
                .into_iter()
                .map(|m| Arc::new(m) as Arc<dyn MusicSourceProvider>)
                .collect(),
        )
    }

    const FAST: Duration = Duration::from_millis(200);

    #[test]
    fn one_slow_source_does_not_block_the_others() {
        block_on(async {
            let mut slow = Mock::new(SourceKind::Qq);
            slow.delay = Some(Duration::from_millis(400));
            let mut fast = Mock::new(SourceKind::Netease);
            fast.search = Ok(vec![track(
                SourceKind::Netease,
                "1",
                "稻香",
                &["周杰伦"],
                200_000,
            )]);

            let result = registry(vec![slow, fast])
                .search_all("稻香", 10, FAST)
                .await;

            assert_eq!(
                result.outcomes.len(),
                2,
                "every queried source must report back"
            );
            let qq = result
                .outcomes
                .iter()
                .find(|o| o.kind == SourceKind::Qq)
                .unwrap();
            assert_eq!(qq.error, Some(SourceError::Timeout));
            let ncm = result
                .outcomes
                .iter()
                .find(|o| o.kind == SourceKind::Netease)
                .unwrap();
            assert_eq!(ncm.tracks.len(), 1, "the healthy source must still return");
            assert_eq!(result.succeeded(), 1);
            assert_eq!(result.total_tracks(), 1);
        });
    }

    #[test]
    fn unsupported_capability_is_reported_not_panicked() {
        block_on(async {
            let mut a = Mock::new(SourceKind::Kuwo);
            a.search = Err(SourceError::Unsupported("search"));
            let mut b = Mock::new(SourceKind::Bilibili);
            b.search = Ok(vec![track(SourceKind::Bilibili, "BV1", "歌", &["UP"], 100)]);

            let result = registry(vec![a, b]).search_all("歌", 5, FAST).await;
            let kuwo = result
                .outcomes
                .iter()
                .find(|o| o.kind == SourceKind::Kuwo)
                .unwrap();
            assert!(matches!(kuwo.error, Some(SourceError::Unsupported(_))));
            assert_eq!(result.succeeded(), 1);
        });
    }

    #[test]
    fn disabled_sources_are_skipped_entirely() {
        block_on(async {
            let mut off = Mock::new(SourceKind::Qq);
            off.enabled = false;
            let on = Mock::new(SourceKind::Netease);

            let reg = registry(vec![off, on]);
            let result = reg.search_all("x", 5, FAST).await;
            assert_eq!(
                result.outcomes.len(),
                1,
                "a disabled source must not be queried"
            );
            assert_eq!(result.outcomes[0].kind, SourceKind::Netease);

            let status = reg.status();
            assert_eq!(status.len(), 2, "status must still list the disabled one");
            assert!(
                !status
                    .iter()
                    .find(|s| s.kind == SourceKind::Qq)
                    .unwrap()
                    .enabled
            );
            assert!(reg.provider(SourceKind::Qq).is_none());
            assert_eq!(reg.default_provider().unwrap().kind(), SourceKind::Netease);
        });
    }

    #[test]
    fn fallback_switches_and_marks_actual_source() {
        block_on(async {
            let mut primary = Mock::new(SourceKind::Netease);
            primary.stream = Err(SourceError::NoPlayableStream);
            primary.search = Ok(vec![]);

            let mut other = Mock::new(SourceKind::Qq);
            other.search = Ok(vec![track(
                SourceKind::Qq,
                "q9",
                "稻香 (Live)",
                &["周杰伦"],
                201_000,
            )]);
            other.stream = Ok(ok_stream("qq:q9"));

            let want = track(SourceKind::Netease, "n1", "稻香", &["周杰伦"], 200_000);
            let resolved = registry(vec![primary, other])
                .resolve_stream_with_fallback(
                    &StreamRequest {
                        track: want,
                        quality: "higher".into(),
                        allow_switch: true,
                    },
                    FAST,
                )
                .await
                .expect("fallback should resolve on qq");

            assert!(resolved.switched);
            assert_eq!(resolved.requested_source, SourceKind::Netease);
            assert_eq!(resolved.actual_source, SourceKind::Qq);
            assert_eq!(resolved.stream.url, "https://cdn.example/qq:q9.mp3");
        });
    }

    #[test]
    fn fallback_is_skipped_when_not_allowed() {
        block_on(async {
            let mut primary = Mock::new(SourceKind::Netease);
            primary.stream = Err(SourceError::NoPlayableStream);
            let mut other = Mock::new(SourceKind::Qq);
            other.search = Ok(vec![track(
                SourceKind::Qq,
                "q1",
                "稻香",
                &["周杰伦"],
                200_000,
            )]);
            other.stream = Ok(ok_stream("qq:q1"));

            let want = track(SourceKind::Netease, "n1", "稻香", &["周杰伦"], 200_000);
            let err = registry(vec![primary, other])
                .resolve_stream_with_fallback(
                    &StreamRequest {
                        track: want,
                        quality: "higher".into(),
                        allow_switch: false,
                    },
                    FAST,
                )
                .await
                .expect_err("must not switch when disabled");
            assert_eq!(
                err,
                SourceError::NoPlayableStream,
                "the original error must surface unchanged"
            );
        });
    }

    #[test]
    fn non_switchable_error_short_circuits_the_search() {
        block_on(async {
            let mut primary = Mock::new(SourceKind::Netease);
            primary.stream = Err(SourceError::AuthExpired);
            let mut other = Mock::new(SourceKind::Qq);
            other.search = Ok(vec![track(
                SourceKind::Qq,
                "q1",
                "稻香",
                &["周杰伦"],
                200_000,
            )]);
            other.stream = Ok(ok_stream("qq:q1"));

            let want = track(SourceKind::Netease, "n1", "稻香", &["周杰伦"], 200_000);
            let reg = registry(vec![primary, other]);
            let err = reg
                .resolve_stream_with_fallback(
                    &StreamRequest {
                        track: want,
                        quality: "higher".into(),
                        allow_switch: true,
                    },
                    FAST,
                )
                .await
                .expect_err("a dead credential cannot be fixed by another source");
            assert_eq!(err, SourceError::AuthExpired);
        });
    }

    #[test]
    fn candidate_outside_the_duration_window_is_rejected() {
        block_on(async {
            let mut primary = Mock::new(SourceKind::Netease);
            primary.stream = Err(SourceError::NoPlayableStream);
            let mut other = Mock::new(SourceKind::Qq);
            // 同名同艺人但差 10 秒，属于另一版
            other.search = Ok(vec![track(
                SourceKind::Qq,
                "q1",
                "稻香",
                &["周杰伦"],
                210_000,
            )]);
            other.stream = Ok(ok_stream("qq:q1"));

            let want = track(SourceKind::Netease, "n1", "稻香", &["周杰伦"], 200_000);
            let err = registry(vec![primary, other])
                .resolve_stream_with_fallback(
                    &StreamRequest {
                        track: want,
                        quality: "higher".into(),
                        allow_switch: true,
                    },
                    FAST,
                )
                .await
                .expect_err("10s apart must not be treated as the same track");
            assert_eq!(err, SourceError::Exhausted);
        });
    }

    #[test]
    fn closest_duration_wins_and_only_the_winner_is_fetched() {
        block_on(async {
            let mut primary = Mock::new(SourceKind::Netease);
            primary.stream = Err(SourceError::NoPlayableStream);

            let mut other = Mock::new(SourceKind::Qq);
            other.search = Ok(vec![
                track(SourceKind::Qq, "far", "稻香", &["周杰伦"], 202_500),
                track(SourceKind::Qq, "near", "稻香", &["周杰伦"], 200_200),
            ]);
            other.stream = Ok(ok_stream("qq:near"));
            let attempts = other.stream_attempts.clone();

            let want = track(SourceKind::Netease, "n1", "稻香", &["周杰伦"], 200_000);
            let resolved = registry(vec![primary, other])
                .resolve_stream_with_fallback(
                    &StreamRequest {
                        track: want,
                        quality: "higher".into(),
                        allow_switch: true,
                    },
                    FAST,
                )
                .await
                .unwrap();
            assert_eq!(resolved.stream.track_uid, "qq:near");
            assert_eq!(
                *attempts.lock().unwrap(),
                vec!["qq:near".to_string()],
                "must not fetch every candidate serially"
            );
        });
    }

    #[test]
    fn candidate_tagged_with_another_source_is_ignored() {
        block_on(async {
            let mut primary = Mock::new(SourceKind::Netease);
            primary.stream = Err(SourceError::NoPlayableStream);
            let mut other = Mock::new(SourceKind::Qq);
            // QQ 源返回了一条被错标成 ncm 的条目，注册表必须丢弃它
            other.search = Ok(vec![track(
                SourceKind::Netease,
                "wrong",
                "稻香",
                &["周杰伦"],
                200_000,
            )]);
            other.stream = Ok(ok_stream("ncm:wrong"));

            let want = track(SourceKind::Netease, "n1", "稻香", &["周杰伦"], 200_000);
            let err = registry(vec![primary, other])
                .resolve_stream_with_fallback(
                    &StreamRequest {
                        track: want,
                        quality: "higher".into(),
                        allow_switch: true,
                    },
                    FAST,
                )
                .await
                .expect_err("cross-tagged rows must not be trusted");
            assert_eq!(err, SourceError::Exhausted);
        });
    }

    #[test]
    fn unregistered_primary_still_falls_back() {
        block_on(async {
            let mut other = Mock::new(SourceKind::Qq);
            other.search = Ok(vec![track(
                SourceKind::Qq,
                "q1",
                "晴天",
                &["周杰伦"],
                260_000,
            )]);
            other.stream = Ok(ok_stream("qq:q1"));

            let want = track(SourceKind::Kuwo, "k1", "晴天", &["周杰伦"], 260_000);
            let resolved = registry(vec![other])
                .resolve_stream_with_fallback(
                    &StreamRequest {
                        track: want,
                        quality: "higher".into(),
                        allow_switch: true,
                    },
                    FAST,
                )
                .await
                .expect("an unregistered original source must not prevent switching");
            assert!(resolved.switched);
            assert_eq!(resolved.actual_source, SourceKind::Qq);
        });
    }

    #[test]
    fn candidate_query_prefers_title_plus_first_artist() {
        let with_artist = track(SourceKind::Netease, "1", "稻香", &["周杰伦", "费玉清"], 100);
        assert_eq!(candidate_query(&with_artist), "稻香 周杰伦");
        let without = track(SourceKind::Netease, "2", "稻香", &[], 100);
        assert_eq!(candidate_query(&without), "稻香");
    }

    #[test]
    fn capabilities_lists_every_registered_provider_in_order() {
        let mut off = Mock::new(SourceKind::Qq);
        off.enabled = false;
        let on = Mock::new(SourceKind::Netease);
        let reg = registry(vec![off, on]);

        let caps = reg.capabilities();
        assert_eq!(caps.len(), 2);
        assert_eq!(caps[0].kind, SourceKind::Qq);
        assert!(!caps[0].enabled);
        assert_eq!(caps[0].capabilities, SourceCapabilities::all());
        assert_eq!(caps[1].kind, SourceKind::Netease);
        assert!(caps[1].enabled);

        assert!(reg.provider(SourceKind::Netease).is_some());
        assert!(reg.provider(SourceKind::Kuwo).is_none(), "未注册");
        assert_eq!(reg.default_provider().unwrap().kind(), SourceKind::Netease);
        assert!(Registry::new(vec![]).default_provider().is_none());
    }

    #[test]
    fn lyrics_route_by_track_uid_and_reject_bad_prefix() {
        block_on(async {
            let reg = registry(vec![Mock::new(SourceKind::Netease)]);
            let payload = reg.get_lyrics("ncm:1", FAST).await.expect("routed");
            assert_eq!(payload.track_uid, "ncm:1");
            assert_eq!(payload.source_kind, "mock");

            assert!(matches!(
                reg.get_lyrics("garbage", FAST).await,
                Err(SourceError::Parse(_))
            ));
            assert!(matches!(
                reg.get_lyrics("qq:1", FAST).await,
                Err(SourceError::Unsupported("source not registered"))
            ));
        });
    }
}
