/**
 * Bilibili 游客身份管理与音频流解析
 *
 * 参考 bili-music 实现（MIT License, Copyright 2026 Jmiao11）
 *
 * 游客取流流程：
 * 1. 访问首页获取 buvid3 Cookie
 * 2. 调用 SPI 接口补领 buvid4
 * 3. 使用 WBI 签名请求 view API（获取视频信息）
 * 4. 使用 WBI 签名请求 playurl API（获取音频直链）
 *
 * 音质档位：
 * - 30280: AAC 192k
 * - 30232: AAC 132k
 * - 30216: AAC 64k
 */

use reqwest::header::{HeaderMap, HeaderValue, COOKIE, REFERER, USER_AGENT};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::sync::RwLock;

use super::wbi;

const HOME_URL: &str = "https://www.bilibili.com/";
const SPI_URL: &str = "https://api.bilibili.com/x/frontend/finger/spi";
const VIEW_URL: &str = "https://api.bilibili.com/x/web-interface/wbi/view";
const PLAYURL_URL: &str = "https://api.bilibili.com/x/player/wbi/playurl";
const NAV_URL: &str = "https://api.bilibili.com/x/web-interface/nav";

const DESKTOP_USER_AGENT: &str = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36";
const BILIBILI_REFERER: &str = "https://www.bilibili.com/";

/// AAC 音质 ID（从高到低）
pub const AAC_AUDIO_IDS: [i64; 3] = [30280, 30232, 30216];

/// 音质档位
#[derive(Clone, Copy, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum AudioQuality {
    #[serde(rename = "highest")]
    Highest, // 192k
    #[serde(rename = "high")]
    High, // 132k
    #[serde(rename = "standard")]
    Standard, // 64k
}

impl AudioQuality {
    pub fn to_qn(&self) -> i64 {
        match self {
            AudioQuality::Highest => 30280,
            AudioQuality::High => 30232,
            AudioQuality::Standard => 30216,
        }
    }
}

/// 游客身份
#[derive(Clone, Debug)]
struct GuestIdentity {
    buvid3: String,
    buvid4: Option<String>,
    b_nut: Option<String>,
    fetched_at: Instant,
}

impl GuestIdentity {
    fn is_valid(&self) -> bool {
        self.buvid3.len() >= 32
            && self.buvid4.is_some()
            && self.fetched_at.elapsed() < Duration::from_secs(3600)
    }

    fn cookie_header(&self) -> String {
        let mut parts = vec![format!("buvid3={}", self.buvid3)];
        if let Some(ref buvid4) = self.buvid4 {
            parts.push(format!("buvid4={}", buvid4));
        }
        if let Some(ref b_nut) = self.b_nut {
            parts.push(format!("b_nut={}", b_nut));
        }
        parts.join("; ")
    }
}

/// WBI 密钥缓存
#[derive(Clone, Debug)]
struct CachedWbiKey {
    mixin_key: String,
    fetched_at: Instant,
}

impl CachedWbiKey {
    fn is_valid(&self) -> bool {
        self.fetched_at.elapsed() < Duration::from_secs(600) // 10 分钟
    }
}

/// Bilibili 游客客户端
#[derive(Clone)]
pub struct BilibiliGuestClient {
    client: reqwest::Client,
    guest_identity: Arc<RwLock<Option<GuestIdentity>>>,
    wbi_cache: Arc<RwLock<Option<CachedWbiKey>>>,
}

impl BilibiliGuestClient {
    pub fn new() -> Self {
        let client = reqwest::Client::builder()
            .cookie_store(false)
            .redirect(reqwest::redirect::Policy::limited(5))
            .timeout(Duration::from_secs(30))
            .build()
            .unwrap();

        Self {
            client,
            guest_identity: Arc::new(RwLock::new(None)),
            wbi_cache: Arc::new(RwLock::new(None)),
        }
    }

    /// 确保游客身份有效
    async fn ensure_guest_identity(&self) -> Result<GuestIdentity, String> {
        // 检查缓存
        {
            let cached = self.guest_identity.read().await;
            if let Some(ref identity) = *cached {
                if identity.is_valid() {
                    return Ok(identity.clone());
                }
            }
        }

        // 重新获取
        let identity = self.fetch_guest_identity().await?;

        // 更新缓存
        {
            let mut cache = self.guest_identity.write().await;
            *cache = Some(identity.clone());
        }

        Ok(identity)
    }

    /// 获取游客身份
    async fn fetch_guest_identity(&self) -> Result<GuestIdentity, String> {
        // 1. 访问首页获取 buvid3
        let home_response = self
            .client
            .get(HOME_URL)
            .header(USER_AGENT, DESKTOP_USER_AGENT)
            .send()
            .await
            .map_err(|e| format!("Failed to fetch home page: {}", e))?;

        let mut buvid3 = None;
        for cookie in home_response.cookies() {
            if cookie.name() == "buvid3" {
                buvid3 = Some(cookie.value().to_string());
                break;
            }
        }

        let buvid3 = buvid3.ok_or("Failed to get buvid3 from home page")?;

        // 2. 调用 SPI 接口补领 buvid4
        let spi_response = self
            .client
            .get(SPI_URL)
            .header(USER_AGENT, DESKTOP_USER_AGENT)
            .header(COOKIE, format!("buvid3={}", buvid3))
            .send()
            .await
            .map_err(|e| format!("Failed to call SPI: {}", e))?;

        let mut buvid4 = None;
        let mut b_nut = None;

        for cookie in spi_response.cookies() {
            match cookie.name() {
                "buvid4" => buvid4 = Some(cookie.value().to_string()),
                "b_nut" => b_nut = Some(cookie.value().to_string()),
                _ => {}
            }
        }

        Ok(GuestIdentity {
            buvid3,
            buvid4,
            b_nut,
            fetched_at: Instant::now(),
        })
    }

    /// 获取 WBI 签名密钥
    async fn get_wbi_key(&self, cookie_header: &str) -> Result<String, String> {
        // 检查缓存
        {
            let cached = self.wbi_cache.read().await;
            if let Some(ref key) = *cached {
                if key.is_valid() {
                    return Ok(key.mixin_key.clone());
                }
            }
        }

        // 从 nav API 获取
        let nav_response = self
            .client
            .get(NAV_URL)
            .header(USER_AGENT, DESKTOP_USER_AGENT)
            .header(REFERER, BILIBILI_REFERER)
            .header(COOKIE, cookie_header)
            .send()
            .await
            .map_err(|e| format!("Failed to fetch nav: {}", e))?;

        let nav_json: serde_json::Value = nav_response
            .json()
            .await
            .map_err(|e| format!("Failed to parse nav JSON: {}", e))?;

        let img_url = nav_json["data"]["wbi_img"]["img_url"]
            .as_str()
            .ok_or("Missing img_url in nav response")?;
        let sub_url = nav_json["data"]["wbi_img"]["sub_url"]
            .as_str()
            .ok_or("Missing sub_url in nav response")?;

        // 提取 key（去除路径和扩展名）
        let img_key = img_url
            .split('/')
            .last()
            .and_then(|s| s.split('.').next())
            .ok_or("Invalid img_url format")?;
        let sub_key = sub_url
            .split('/')
            .last()
            .and_then(|s| s.split('.').next())
            .ok_or("Invalid sub_url format")?;

        let mixin_key = wbi::get_mixin_key(img_key, sub_key);

        // 更新缓存
        {
            let mut cache = self.wbi_cache.write().await;
            *cache = Some(CachedWbiKey {
                mixin_key: mixin_key.clone(),
                fetched_at: Instant::now(),
            });
        }

        Ok(mixin_key)
    }

    /// 获取视频信息
    pub async fn get_video_info(&self, bvid: &str) -> Result<VideoInfo, String> {
        let guest = self.ensure_guest_identity().await?;
        let cookie_header = guest.cookie_header();
        let mixin_key = self.get_wbi_key(&cookie_header).await?;

        let mut params = BTreeMap::new();
        params.insert("bvid".to_string(), bvid.to_string());

        let wts = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_secs();

        let signed_query = wbi::sign_parameters(params, &mixin_key, wts);
        let url = format!("{}?{}", VIEW_URL, signed_query);

        let response = self
            .client
            .get(&url)
            .header(USER_AGENT, DESKTOP_USER_AGENT)
            .header(REFERER, BILIBILI_REFERER)
            .header(COOKIE, &cookie_header)
            .send()
            .await
            .map_err(|e| format!("Failed to fetch video info: {}", e))?;

        let json: serde_json::Value = response
            .json()
            .await
            .map_err(|e| format!("Failed to parse video info JSON: {}", e))?;

        if json["code"].as_i64() != Some(0) {
            return Err(format!(
                "Video info API error: {}",
                json["message"].as_str().unwrap_or("Unknown")
            ));
        }

        let data = &json["data"];
        let title = data["title"].as_str().unwrap_or("").to_string();
        let cid = data["cid"].as_i64().ok_or("Missing cid")?;
        let duration = data["duration"].as_i64().unwrap_or(0);

        Ok(VideoInfo {
            bvid: bvid.to_string(),
            title,
            cid,
            duration,
        })
    }

    /// 获取音频播放 URL
    pub async fn get_playurl(
        &self,
        bvid: &str,
        cid: i64,
        quality: AudioQuality,
    ) -> Result<String, String> {
        let guest = self.ensure_guest_identity().await?;
        let cookie_header = guest.cookie_header();
        let mixin_key = self.get_wbi_key(&cookie_header).await?;

        let mut params = BTreeMap::new();
        params.insert("bvid".to_string(), bvid.to_string());
        params.insert("cid".to_string(), cid.to_string());
        params.insert("qn".to_string(), quality.to_qn().to_string());
        params.insert("fnval".to_string(), "16".to_string()); // 仅音频
        params.insert("fnver".to_string(), "0".to_string());
        params.insert("fourk".to_string(), "1".to_string());

        let wts = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_secs();

        let signed_query = wbi::sign_parameters(params, &mixin_key, wts);
        let url = format!("{}?{}", PLAYURL_URL, signed_query);

        let response = self
            .client
            .get(&url)
            .header(USER_AGENT, DESKTOP_USER_AGENT)
            .header(REFERER, BILIBILI_REFERER)
            .header(COOKIE, &cookie_header)
            .send()
            .await
            .map_err(|e| format!("Failed to fetch playurl: {}", e))?;

        let json: serde_json::Value = response
            .json()
            .await
            .map_err(|e| format!("Failed to parse playurl JSON: {}", e))?;

        if json["code"].as_i64() != Some(0) {
            return Err(format!(
                "Playurl API error: {}",
                json["message"].as_str().unwrap_or("Unknown")
            ));
        }

        // 提取音频 URL
        let dash = &json["data"]["dash"];
        let audio_list = dash["audio"]
            .as_array()
            .ok_or("Missing audio array in playurl response")?;

        if audio_list.is_empty() {
            return Err("No audio streams available".to_string());
        }

        // 返回第一个音频流的 URL
        let url = audio_list[0]["base_url"]
            .as_str()
            .ok_or("Missing base_url in audio stream")?
            .to_string();

        Ok(url)
    }
}

/// 视频信息
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct VideoInfo {
    pub bvid: String,
    pub title: String,
    pub cid: i64,
    pub duration: i64,
}

impl Default for BilibiliGuestClient {
    fn default() -> Self {
        Self::new()
    }
}
