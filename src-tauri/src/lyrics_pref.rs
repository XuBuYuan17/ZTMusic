//! 歌词四级优先级：手动绑定 → 自动记忆 → 本源 → 跨源匹配。
//!
//! 为什么需要它：网易云的行级 LRC 常常缺译文或整条缺失，而哲听的播放链路只吃行级
//! 时间戳（不改弹簧引擎），所以"换一条同歌别的源的行"是真实需求。手动绑定是用户意图，
//! 必须永远压过引擎的自动选择；自动命中记下来是为了下一行不必再花一次搜索往返。
//!
//! 与取流回退共用同一套同曲判定（`normalize::same_track`：归一化标题 + 归一化艺人
//! + 时长差 ≤ 3s），所以两条链路对"是不是同一首歌"不会出现两种答案。
//!
//! 预算说明：四级是**逐级各自**限时（`budget`），最坏情况总耗时接近 4×budget 再加
//! 一次候选搜索。歌词不是首帧阻塞项，值由调用方（PR-E 的命令面）决定，不在这里替它定。

use std::time::{Duration, SystemTime, UNIX_EPOCH};

use crate::db::{self, Db};
use crate::sources::{LyricPayload, Registry, SourceError, TrackMeta};

/// 命中层级。`rank` 越小优先级越高；顺序写死在枚举里，因为它就是这套逻辑的语义。
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum LyricOrigin {
    /// 用户手动指定的歌词条目
    Manual,
    /// 引擎上次自动命中后记下的条目
    Remembered,
    /// 曲目自己所在源的歌词
    Native,
    /// 跨源搜索后挑出来的同曲条目
    CrossSource,
}

impl LyricOrigin {
    pub fn rank(self) -> u8 {
        match self {
            LyricOrigin::Manual => 1,
            LyricOrigin::Remembered => 2,
            LyricOrigin::Native => 3,
            LyricOrigin::CrossSource => 4,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            LyricOrigin::Manual => "manual",
            LyricOrigin::Remembered => "remembered",
            LyricOrigin::Native => "native",
            LyricOrigin::CrossSource => "cross-source",
        }
    }
}

/// 一次未命中的记录，按尝试顺序累积。
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LyricMiss {
    pub origin: LyricOrigin,
    /// 这一级实际去取的 `track_uid`
    pub target: String,
    pub reason: String,
}

#[derive(Clone, Debug)]
pub struct ResolvedLyric {
    pub payload: LyricPayload,
    pub origin: LyricOrigin,
    /// 生效的毫秒偏移。它属于偏好行、与本次命中哪一级无关，所以任何一级都要带上。
    pub offset_ms: i64,
    pub misses: Vec<LyricMiss>,
    /// 本次跨源命中是否写回了偏好表（被手动绑定挡住时为 `false`）。
    pub remembered: bool,
}

pub struct LyricResolver<'a> {
    db: &'a Db,
    registry: &'a Registry,
    budget: Duration,
}

impl<'a> LyricResolver<'a> {
    pub fn new(db: &'a Db, registry: &'a Registry, budget: Duration) -> Self {
        LyricResolver { db, registry, budget }
    }

    /// 逐级尝试。任何一级失败都记进 `misses` 并降级，四级全空才返回 `Exhausted`。
    pub async fn resolve(&self, user_id: i64, track: &TrackMeta) -> Result<ResolvedLyric, SourceError> {
        let mut misses = Vec::new();
        // 偏好表读失败只影响前两级和偏移，不该让"本源有没有歌词"这件事一起失败。
        let pref = self.read_pref(user_id, &track.track_uid, &mut misses);
        let offset_ms = pref.as_ref().map(|p| p.offset_ms).unwrap_or(0);

        for origin in [LyricOrigin::Manual, LyricOrigin::Remembered] {
            let Some(target) = bound_target(&pref, origin) else { continue };
            match self.fetch(&target).await {
                Ok(payload) => return Ok(ResolvedLyric { payload, origin, offset_ms, misses, remembered: false }),
                Err(error) => misses.push(LyricMiss { origin, target, reason: error.to_string() }),
            }
        }

        match self.fetch(&track.track_uid).await {
            Ok(payload) => {
                return Ok(ResolvedLyric { payload, origin: LyricOrigin::Native, offset_ms, misses, remembered: false })
            }
            Err(error) => misses.push(LyricMiss { origin: LyricOrigin::Native, target: track.track_uid.clone(), reason: error.to_string() }),
        }

        for candidate in self.registry.candidates_for(track, self.budget).await {
            if candidate.track_uid == track.track_uid {
                continue; // 本源刚试过，不再重复
            }
            match self.fetch(&candidate.track_uid).await {
                Ok(payload) => {
                    let remembered = self.remember(user_id, &track.track_uid, &payload);
                    return Ok(ResolvedLyric { payload, origin: LyricOrigin::CrossSource, offset_ms, misses, remembered });
                }
                Err(error) => misses.push(LyricMiss { origin: LyricOrigin::CrossSource, target: candidate.track_uid.clone(), reason: error.to_string() }),
            }
        }

        // 全失败时把逐环原因落到日志：只回一个 Exhausted 的话，线上根本查不出
        // 是偏好指向的条目坏了、本源空、还是候选里根本没一首对得上。
        log::warn!("lyric resolve exhausted for {}: {:?}", track.track_uid, misses);
        Err(SourceError::Exhausted)
    }

    /// 用户手动绑定。落库带 `is_manual = true`，之后引擎的自动记忆再也覆盖不掉它。
    pub fn bind(&self, user_id: i64, track_uid: &str, lyric_uid: &str, offset_ms: i64, now_ms: i64) -> Result<(), SourceError> {
        let source_kind = lyric_source_kind(lyric_uid);
        let conn = self.db.conn();
        let stored = db::set_lyric_pref(&conn, user_id, track_uid, &source_kind, lyric_uid, offset_ms, true, now_ms);
        if stored.is_ok() { enqueue_pref(&conn, user_id, track_uid, db::OutboxOp::Upsert, now_ms); }
        self.map_storage(stored)
    }

    /// 只改偏移，不动绑定关系与手动标记（播放页拖歌词轴的场景）。
    pub fn set_offset(&self, user_id: i64, track: &TrackMeta, offset_ms: i64, now_ms: i64) -> Result<(), SourceError> {
        let conn = self.db.conn();
        let existing = self.map_storage(db::get_lyric_pref(&conn, user_id, &track.track_uid))?;
        let pref = existing.unwrap_or(db::LyricPref {
            source_kind: track.source.as_str().to_string(),
            binding_id: String::new(),
            offset_ms: 0,
            is_manual: false,
            updated_at: now_ms,
        });
        let stored = db::set_lyric_pref(
            &conn,
            user_id,
            &track.track_uid,
            &pref.source_kind,
            &pref.binding_id,
            offset_ms,
            pref.is_manual,
            now_ms,
        );
        if stored.is_ok() { enqueue_pref(&conn, user_id, &track.track_uid, db::OutboxOp::Upsert, now_ms); }
        self.map_storage(stored)
    }

    /// 解绑并清偏移，回到"由引擎自己判"的状态。
    pub fn unbind(&self, user_id: i64, track_uid: &str, now_ms: i64) -> Result<(), SourceError> {
        let conn = self.db.conn();
        let stored = db::set_lyric_pref(&conn, user_id, track_uid, "", "", 0, false, now_ms);
        if stored.is_ok() { enqueue_pref(&conn, user_id, track_uid, db::OutboxOp::Delete, now_ms); }
        self.map_storage(stored)
    }

    /// 取一层歌词。"接口成功但正文是空串"算未命中——不少源在没歌词时就是这么回的，
    /// 直接交出去会让界面一片空白而不是继续找下一个源。
    async fn fetch(&self, uid: &str) -> Result<LyricPayload, SourceError> {
        let payload = self.registry.get_lyrics(uid, self.budget).await?;
        if payload.lrc.trim().is_empty() {
            return Err(SourceError::Parse("empty lyric body".to_string()));
        }
        Ok(payload)
    }

    fn read_pref(&self, user_id: i64, track_uid: &str, misses: &mut Vec<LyricMiss>) -> Option<db::LyricPref> {
        match db::get_lyric_pref(&self.db.conn(), user_id, track_uid) {
            Ok(pref) => pref,
            Err(error) => {
                misses.push(LyricMiss { origin: LyricOrigin::Manual, target: track_uid.to_string(), reason: format!("pref unreadable: {error}") });
                None
            }
        }
    }

    /// 记一次自动命中。写失败不改变本次结果（歌词已经拿到了），返回值只用于观察。
    fn remember(&self, user_id: i64, track_uid: &str, payload: &LyricPayload) -> bool {
        let now_ms = SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_millis() as i64).unwrap_or(0);
        let conn = self.db.conn();
        let applied = db::remember_auto_pref(&conn, user_id, track_uid, &payload.source_kind, &payload.track_uid, now_ms).unwrap_or_else(|error| {
            log::warn!("lyric pref remember failed for {track_uid}: {error}");
            false
        });
        if applied { enqueue_pref(&conn, user_id, track_uid, db::OutboxOp::Upsert, now_ms); }
        applied
    }

    /// 本地库失败一律归到 `Storage`：既不是解析问题也不是网络问题，换源更救不回来。
    fn map_storage<T>(&self, result: rusqlite::Result<T>) -> Result<T, SourceError> {
        result.map_err(|error| SourceError::Storage(error.to_string()))
    }
}

/// 第 1/2 级实际要取的条目：手动行只认 `is_manual`，自动行只认非手动，两者都要求
/// `binding_id` 非空（空表示没绑过别的条目，直接跳到本源那一级）。
fn bound_target(pref: &Option<db::LyricPref>, origin: LyricOrigin) -> Option<String> {
    let pref = pref.as_ref()?;
    if pref.binding_id.is_empty() {
        return None;
    }
    match origin {
        LyricOrigin::Manual if pref.is_manual => Some(pref.binding_id.clone()),
        LyricOrigin::Remembered if !pref.is_manual => Some(pref.binding_id.clone()),
        _ => None,
    }
}

/// 歌词偏好属于同步的第四张表：每次本地写入在同一连接上追加 outbox，供阶段 2 推送。
/// enqueue 失败不改变偏好本身的写入结果（同步失败可在下次写入或重建 outbox 时补齐）。
fn enqueue_pref(conn: &rusqlite::Connection, user_id: i64, track_uid: &str, op: db::OutboxOp, now_ms: i64) {
    let payload = serde_json::json!({ "trackUid": track_uid }).to_string();
    if let Err(error) = db::enqueue(conn, user_id, db::OutboxTarget::LyricMatchPrefs, 0, op, &payload, now_ms) {
        log::warn!("lyric pref outbox enqueue failed for {track_uid}: {error}");
    }
}

/// 从 `track_uid` 前缀取源标识，供偏好表的 `source_kind` 列记录。
fn lyric_source_kind(lyric_uid: &str) -> String {
    crate::db::parse_track_uid(lyric_uid)
        .map(|(source, _)| source.as_str().to_string())
        .unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::sources::{BoxFuture, MusicSourceProvider, PlaylistPage, PlaylistRef, SearchPage, SearchQuery, SourceKind, StreamInfo};
    use std::sync::Arc;

    const BUDGET: Duration = Duration::from_millis(500);

    /// 可控假音源。`lrc` 为空串用来模拟"接口 200 但没有歌词"。
    struct Fake {
        kind: SourceKind,
        lrc: &'static str,
        fail: bool,
        /// 该源能搜到的条目（只有跨源那一级会用到）
        yields: Vec<TrackMeta>,
    }

    impl Fake {
        fn new(kind: SourceKind, lrc: &'static str) -> Self {
            Fake { kind, lrc, fail: false, yields: Vec::new() }
        }
        fn dead(kind: SourceKind) -> Self {
            Fake { kind, lrc: "", fail: true, yields: Vec::new() }
        }
    }

    impl MusicSourceProvider for Fake {
        fn kind(&self) -> SourceKind {
            self.kind
        }
        fn search(&self, _query: SearchQuery) -> BoxFuture<'_, Result<SearchPage, SourceError>> {
            let yields = self.yields.clone();
            Box::pin(async move { Ok(SearchPage { tracks: yields }) })
        }
        fn get_stream_url(&self, _track_uid: &str, _quality: &str) -> BoxFuture<'_, Result<StreamInfo, SourceError>> {
            // `Unsupported` 带的是 &'static str（能力名，不是运行期拼的字符串）
            Box::pin(async { Err(SourceError::Unsupported("stream")) })
        }
        fn get_lyrics(&self, track_uid: &str) -> BoxFuture<'_, Result<LyricPayload, SourceError>> {
            let uid = track_uid.to_string();
            let kind = self.kind;
            let (lrc, fail) = (self.lrc, self.fail);
            Box::pin(async move {
                if fail {
                    return Err(SourceError::Network("provider down".to_string()));
                }
                Ok(LyricPayload {
                    track_uid: uid,
                    lrc: lrc.to_string(),
                    translation: None,
                    source_kind: kind.as_str().to_string(),
                })
            })
        }
        fn get_playlist(&self, _playlist: PlaylistRef) -> BoxFuture<'_, Result<PlaylistPage, SourceError>> {
            Box::pin(async { Err(SourceError::Unsupported("playlist")) })
        }
    }

    fn track(uid: &str, kind: SourceKind) -> TrackMeta {
        TrackMeta {
            track_uid: uid.to_string(),
            source: kind,
            source_id: uid.split(':').nth(1).unwrap_or_default().to_string(),
            title: "晴天".into(),
            artists: vec!["周杰伦".into()],
            album: "叶惠美".into(),
            duration_ms: 255_000,
            cover_url: String::new(),
        }
    }

    fn db_with_user() -> Db {
        let db = Db::open_in_memory().unwrap();
        db.conn()
            .execute(
                "INSERT INTO local_users (id, email, password_hash, created_at, updated_at) VALUES (1, 'a@b.c', 'x', 1, 1)",
                [],
            )
            .unwrap();
        db
    }

    /// `LyricResolver` 借用 `Registry`，所以两者必须在测试里分别建，不能塞进一个
    /// 返回元组的辅助函数（会自引用）。
    fn providers(list: Vec<Arc<Fake>>) -> Vec<Arc<dyn MusicSourceProvider>> {
        list.into_iter().map(|p| p as Arc<dyn MusicSourceProvider>).collect()
    }

    #[tokio::test]
    async fn native_is_used_without_any_pref() {
        let db = db_with_user();
        let ncm = Arc::new(Fake::new(SourceKind::Netease, "[00:01.00]主源歌词"));
        let registry = Registry::new(providers(vec![ncm]));
        let r = LyricResolver::new(&db, &registry, BUDGET);

        let got = r.resolve(1, &track("ncm:1", SourceKind::Netease)).await.unwrap();
        assert_eq!(got.origin, LyricOrigin::Native);
        assert_eq!(got.payload.lrc, "[00:01.00]主源歌词");
        assert!(got.misses.is_empty(), "没有偏好记录时不该产生前两级尝试：{:?}", got.misses);
        assert_eq!(got.offset_ms, 0);
        assert!(!got.remembered, "本源命中不需要记忆，它是确定的");
    }

    #[tokio::test]
    async fn manual_binding_beats_native_and_keeps_offset() {
        let db = db_with_user();
        let ncm = Arc::new(Fake::new(SourceKind::Netease, "[00:01.00]主源歌词"));
        let qq = Arc::new(Fake::new(SourceKind::Qq, "[00:01.00]用户挑的那条"));
        let registry = Registry::new(providers(vec![ncm, qq]));
        let r = LyricResolver::new(&db, &registry, BUDGET);

        r.bind(1, "ncm:1", "qq:9", 1200, 5).unwrap();
        let got = r.resolve(1, &track("ncm:1", SourceKind::Netease)).await.unwrap();
        assert_eq!(got.origin, LyricOrigin::Manual);
        assert_eq!((got.payload.track_uid.as_str(), got.offset_ms), ("qq:9", 1200), "偏移随偏好一起生效");
        assert_eq!(got.payload.lrc, "[00:01.00]用户挑的那条");
        assert_eq!(got.misses, Vec::new());

        let pref = db::get_lyric_pref(&db.conn(), 1, "ncm:1").unwrap().unwrap();
        assert_eq!((pref.binding_id.as_str(), pref.is_manual), ("qq:9", true));
    }

    #[tokio::test]
    async fn remembered_binding_is_tried_before_native() {
        let db = db_with_user();
        let ncm = Arc::new(Fake::new(SourceKind::Netease, "[00:01.00]主源歌词"));
        let qq = Arc::new(Fake::new(SourceKind::Qq, "[00:01.00]上次记住的"));
        let registry = Registry::new(providers(vec![ncm, qq]));
        let r = LyricResolver::new(&db, &registry, BUDGET);

        db::remember_auto_pref(&db.conn(), 1, "ncm:1", "qq", "qq:3", 7).unwrap();
        let got = r.resolve(1, &track("ncm:1", SourceKind::Netease)).await.unwrap();
        assert_eq!(got.origin, LyricOrigin::Remembered);
        assert_eq!(got.payload.track_uid, "qq:3");
        assert!(got.misses.is_empty());
    }

    #[tokio::test]
    async fn stale_binding_falls_through_and_is_recorded() {
        let db = db_with_user();
        // 手动绑定指向 qq 源的条目，而 qq 整个宕机
        let ncm = Arc::new(Fake::new(SourceKind::Netease, "[00:01.00]主源歌词"));
        let qq = Arc::new(Fake::dead(SourceKind::Qq));
        let registry = Registry::new(providers(vec![ncm, qq]));
        let r = LyricResolver::new(&db, &registry, BUDGET);

        r.bind(1, "ncm:1", "qq:404", 0, 5).unwrap();
        let got = r.resolve(1, &track("ncm:1", SourceKind::Netease)).await.unwrap();
        assert_eq!(got.origin, LyricOrigin::Native, "绑定条目取不到时必须继续降级，而不是整次失败");
        assert_eq!(got.misses.len(), 1, "{:?}", got.misses);
        assert_eq!((got.misses[0].origin, got.misses[0].target.as_str()), (LyricOrigin::Manual, "qq:404"));
        assert!(got.misses[0].reason.contains("provider down"), "失败原因要能看出是哪一环：{}", got.misses[0].reason);
    }

    #[tokio::test]
    async fn empty_lyric_body_counts_as_a_miss() {
        let db = db_with_user();
        // 本源返回 200 + 空白正文（网易云没歌词时就是这个形状）
        let ncm = Arc::new(Fake::new(SourceKind::Netease, "   "));
        let mut bili = Fake::new(SourceKind::Bilibili, "[00:01.00]bili 行");
        // 故意混入一条被错标成 ncm 的条目，验证跨源候选不会把主曲目自己再取一遍
        bili.yields = vec![track("ncm:1", SourceKind::Netease), track("bili:7", SourceKind::Bilibili)];
        let bili = Arc::new(bili);
        let registry = Registry::new(providers(vec![ncm, bili]));
        let r = LyricResolver::new(&db, &registry, BUDGET);

        let got = r.resolve(1, &track("ncm:1", SourceKind::Netease)).await.unwrap();
        assert_eq!(got.origin, LyricOrigin::CrossSource);
        assert_eq!(got.payload.track_uid, "bili:7");
        assert_eq!(got.misses.len(), 1, "只有本源空这一条未命中：{:?}", got.misses);
        assert_eq!(got.misses[0].origin, LyricOrigin::Native);
        assert_eq!(db::get_lyric_pref(&db.conn(), 1, "ncm:1").unwrap().unwrap().binding_id, "bili:7");
    }

    #[tokio::test]
    async fn cross_source_hit_is_remembered_and_reused() {
        let db = db_with_user();
        let ncm = Arc::new(Fake::new(SourceKind::Netease, ""));
        let mut qq = Fake::new(SourceKind::Qq, "[00:02.00]跨源歌词");
        qq.yields = vec![track("qq:8", SourceKind::Qq)];
        let qq = Arc::new(qq);
        let registry = Registry::new(providers(vec![ncm, qq]));
        let r = LyricResolver::new(&db, &registry, BUDGET);

        let got = r.resolve(1, &track("ncm:1", SourceKind::Netease)).await.unwrap();
        assert_eq!(got.origin, LyricOrigin::CrossSource);
        assert!(got.remembered, "命中后要落库，下次省一次搜索往返");
        let pref = db::get_lyric_pref(&db.conn(), 1, "ncm:1").unwrap().unwrap();
        assert_eq!((pref.source_kind.as_str(), pref.binding_id.as_str(), pref.is_manual), ("qq", "qq:8", false));

        // 第二次解析直接走 Remembered 级，不再跨源搜索
        let again = r.resolve(1, &track("ncm:1", SourceKind::Netease)).await.unwrap();
        assert_eq!(again.origin, LyricOrigin::Remembered);
        assert_eq!(again.payload.track_uid, "qq:8");
    }

    #[tokio::test]
    async fn auto_memory_never_clobbers_a_manual_row() {
        let db = db_with_user();
        let ncm = Arc::new(Fake::new(SourceKind::Netease, ""));
        let dead = Arc::new(Fake::dead(SourceKind::Qq));
        let mut bili = Fake::new(SourceKind::Bilibili, "[00:01.00]bili 歌词");
        bili.yields = vec![track("bili:5", SourceKind::Bilibili)];
        let bili = Arc::new(bili);
        let registry = Registry::new(providers(vec![ncm, dead, bili]));
        let r = LyricResolver::new(&db, &registry, BUDGET);

        r.bind(1, "ncm:1", "qq:gone", -300, 5).unwrap();
        let got = r.resolve(1, &track("ncm:1", SourceKind::Netease)).await.unwrap();
        assert_eq!(got.origin, LyricOrigin::CrossSource);
        assert!(!got.remembered, "用户手动绑着，引擎不许改写这一行");
        assert_eq!(got.offset_ms, -300, "偏移仍按用户的手动值");

        let pref = db::get_lyric_pref(&db.conn(), 1, "ncm:1").unwrap().unwrap();
        assert_eq!((pref.binding_id.as_str(), pref.offset_ms, pref.is_manual), ("qq:gone", -300, true));
    }

    #[tokio::test]
    async fn exhausted_when_no_layer_has_a_usable_lyric() {
        let db = db_with_user();
        let ncm = Arc::new(Fake::new(SourceKind::Netease, ""));
        let registry = Registry::new(providers(vec![Arc::clone(&ncm)]));
        let r = LyricResolver::new(&db, &registry, BUDGET);

        assert_eq!(r.resolve(1, &track("ncm:1", SourceKind::Netease)).await.unwrap_err(), SourceError::Exhausted);
        // 手动绑定指向坏条目时也一律降级到 Exhausted，不误报成上游问题
        let dead = Arc::new(Fake::dead(SourceKind::Qq));
        let registry = Registry::new(providers(vec![Arc::clone(&ncm), dead]));
        let r = LyricResolver::new(&db, &registry, BUDGET);
        r.bind(1, "ncm:1", "qq:x", 0, 5).unwrap();
        assert_eq!(r.resolve(1, &track("ncm:1", SourceKind::Netease)).await.unwrap_err(), SourceError::Exhausted);
    }

    #[tokio::test]
    async fn set_offset_keeps_binding_and_unbind_clears_both() {
        let db = db_with_user();
        let ncm = Arc::new(Fake::new(SourceKind::Netease, "[00:01.00]x"));
        let qq = Arc::new(Fake::new(SourceKind::Qq, "[00:01.00]y"));
        let registry = Registry::new(providers(vec![ncm, qq]));
        let r = LyricResolver::new(&db, &registry, BUDGET);

        r.bind(1, "ncm:1", "qq:2", 0, 5).unwrap();
        r.set_offset(1, &track("ncm:1", SourceKind::Netease), 900, 6).unwrap();
        let pref = db::get_lyric_pref(&db.conn(), 1, "ncm:1").unwrap().unwrap();
        assert_eq!((pref.binding_id.as_str(), pref.offset_ms, pref.is_manual), ("qq:2", 900, true), "调偏移不能把绑定或手动标记弄丢");

        r.unbind(1, "ncm:1", 7).unwrap();
        let pref = db::get_lyric_pref(&db.conn(), 1, "ncm:1").unwrap().unwrap();
        assert_eq!((pref.binding_id.as_str(), pref.offset_ms, pref.is_manual), ("", 0, false));
        let got = r.resolve(1, &track("ncm:1", SourceKind::Netease)).await.unwrap();
        assert_eq!(got.origin, LyricOrigin::Native);
    }

    #[tokio::test]
    async fn set_offset_on_a_track_without_pref_creates_an_auto_row() {
        let db = db_with_user();
        let ncm = Arc::new(Fake::new(SourceKind::Netease, "[00:01.00]x"));
        let registry = Registry::new(providers(vec![ncm]));
        let r = LyricResolver::new(&db, &registry, BUDGET);

        r.set_offset(1, &track("ncm:1", SourceKind::Netease), 450, 6).unwrap();
        let pref = db::get_lyric_pref(&db.conn(), 1, "ncm:1").unwrap().unwrap();
        assert_eq!((pref.source_kind.as_str(), pref.binding_id.as_str(), pref.offset_ms, pref.is_manual), ("ncm", "", 450, false));
        // 没有绑定条目 → 前两级跳过，本源命中，偏移照样带上
        let got = r.resolve(1, &track("ncm:1", SourceKind::Netease)).await.unwrap();
        assert_eq!((got.origin, got.offset_ms), (LyricOrigin::Native, 450));
    }

    #[test]
    fn rank_orders_the_four_levels() {
        assert_eq!(
            [LyricOrigin::CrossSource, LyricOrigin::Native, LyricOrigin::Remembered, LyricOrigin::Manual]
                .iter()
                .copied()
                .map(|o| (o.rank(), o.as_str()))
                .collect::<Vec<_>>(),
            vec![(4, "cross-source"), (3, "native"), (2, "remembered"), (1, "manual")]
        );
    }

    #[test]
    fn bound_target_requires_a_non_empty_binding_and_matches_the_flag() {
        assert_eq!(bound_target(&None, LyricOrigin::Manual), None);
        let manual = Some(db::LyricPref { source_kind: "qq".into(), binding_id: "qq:1".into(), offset_ms: 0, is_manual: true, updated_at: 1 });
        assert_eq!(bound_target(&manual, LyricOrigin::Manual).as_deref(), Some("qq:1"));
        assert_eq!(bound_target(&manual, LyricOrigin::Remembered), None, "手动行不能当自动行用");
        let auto = Some(db::LyricPref { source_kind: "qq".into(), binding_id: "qq:1".into(), offset_ms: 0, is_manual: false, updated_at: 1 });
        assert_eq!(bound_target(&auto, LyricOrigin::Manual), None);
        assert_eq!(bound_target(&auto, LyricOrigin::Remembered).as_deref(), Some("qq:1"));
        let no_binding = Some(db::LyricPref { source_kind: "qq".into(), binding_id: String::new(), offset_ms: 0, is_manual: true, updated_at: 1 });
        assert_eq!(bound_target(&no_binding, LyricOrigin::Manual), None, "binding_id 为空表示没绑过别的条目");
    }

    #[test]
    fn lyric_source_kind_reads_the_uid_prefix() {
        assert_eq!(lyric_source_kind("ncm:12"), "ncm");
        assert_eq!(lyric_source_kind("webdav:https://h:8443/a.mp3"), "webdav");
        assert_eq!(lyric_source_kind("garbage"), "", "认不出的 uid 记空串而不是猜一个源");
    }
}
