/**
 * Bilibili 音源模块
 *
 * 参考实现：
 * - bili-music (MIT License, Copyright 2026 Jmiao11)
 * - BBPlayer (MIT License, Copyright 2025 Roitium)
 *
 * 功能：
 * - 游客身份管理（buvid3 + buvid4）
 * - 视频搜索与重排
 * - 音频流解析（游客取流）
 * - WBI 签名
 */

pub mod wbi;
pub mod guest_client;
pub mod search;
pub mod commands;

pub use guest_client::{BilibiliGuestClient, VideoInfo, AudioQuality};
pub use search::{SearchVideo, rerank_search_results};
pub use commands::BilibiliState;
