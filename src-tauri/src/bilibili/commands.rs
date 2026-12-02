/**
 * Bilibili Tauri Commands
 *
 * 暴露给前端的 IPC 接口：
 * - bilibili_video_info: 获取视频信息
 * - bilibili_playurl: 获取音频播放 URL
 * - bilibili_search: 搜索视频（待实现完整搜索 API）
 */

use tauri::State;
use crate::bilibili::{BilibiliGuestClient, VideoInfo, AudioQuality};

/// Bilibili 客户端状态
pub struct BilibiliState {
    pub client: BilibiliGuestClient,
}

impl Default for BilibiliState {
    fn default() -> Self {
        Self {
            client: BilibiliGuestClient::new(),
        }
    }
}

/// 获取视频信息
#[tauri::command]
pub async fn bilibili_video_info(
    state: State<'_, BilibiliState>,
    bvid: String,
) -> Result<VideoInfo, String> {
    state.client.get_video_info(&bvid).await
}

/// 获取音频播放 URL
#[tauri::command]
pub async fn bilibili_playurl(
    state: State<'_, BilibiliState>,
    bvid: String,
    cid: i64,
    quality: String,
) -> Result<String, String> {
    let quality_enum = match quality.as_str() {
        "highest" => AudioQuality::Highest,
        "high" => AudioQuality::High,
        "standard" => AudioQuality::Standard,
        _ => AudioQuality::Standard,
    };

    state.client.get_playurl(&bvid, cid, quality_enum).await
}

/// 搜索视频（临时实现，返回空列表）
/// TODO: 实现完整的 B 站搜索 API 调用
#[tauri::command]
pub async fn bilibili_search(
    _state: State<'_, BilibiliState>,
    _keyword: String,
) -> Result<Vec<VideoInfo>, String> {
    // 临时返回空列表
    // 完整实现需要：
    // 1. 调用 B 站搜索 API
    // 2. 解析响应
    // 3. 调用 rerank_search_results 重排
    Ok(Vec::new())
}
