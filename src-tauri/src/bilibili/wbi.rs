/**
 * WBI 签名实现
 *
 * 参考 bili-music 实现（MIT License, Copyright 2026 Jmiao11）
 * https://github.com/Jmiao11/bili-music/blob/master/src-tauri/src/wbi.rs
 *
 * WBI（Web Bilibili Interface）是 B 站的接口签名机制，用于防爬和风控。
 *
 * 签名流程：
 * 1. 获取 img_key 和 sub_key（从首页或 nav API）
 * 2. 提取 key 并拼接成 mixin_key（取前 32 位）
 * 3. 添加 wts（时间戳）到参数
 * 4. 参数按 key 排序并 URL 编码
 * 5. 拼接 mixin_key 并计算 MD5
 * 6. 添加 w_rid 参数
 */

use std::collections::BTreeMap;

/// WBI 签名盐值映射表（固定顺序）
/// 用于从 img_key 和 sub_key 中提取字符
const MIXIN_KEY_ENC_TAB: [usize; 64] = [
    46, 47, 18, 2, 53, 8, 23, 32, 15, 50, 10, 31, 58, 3, 45, 35,
    27, 43, 5, 49, 33, 9, 42, 19, 29, 28, 14, 39, 12, 38, 41, 13,
    37, 48, 7, 16, 24, 55, 40, 61, 26, 17, 0, 1, 60, 51, 30, 4,
    22, 25, 54, 21, 56, 59, 6, 63, 57, 62, 11, 36, 20, 34, 44, 52,
];

/// 从 img_key 和 sub_key 生成 mixin_key
///
/// # 参数
/// - `img_key`: 图片 key（从 B 站 nav API 获取）
/// - `sub_key`: 子 key（从 B 站 nav API 获取）
///
/// # 返回
/// 32 位的 mixin_key
pub fn get_mixin_key(img_key: &str, sub_key: &str) -> String {
    let combined = format!("{}{}", img_key, sub_key);
    let chars: Vec<char> = combined.chars().collect();

    let mut mixin_key = String::with_capacity(32);
    for &index in MIXIN_KEY_ENC_TAB.iter().take(32) {
        if index < chars.len() {
            mixin_key.push(chars[index]);
        }
    }

    mixin_key
}

/// 对参数进行 WBI 签名
///
/// # 参数
/// - `params`: 请求参数（BTreeMap 自动按 key 排序）
/// - `mixin_key`: 通过 get_mixin_key 生成的密钥
/// - `wts`: 时间戳（秒）
///
/// # 返回
/// 签名后的查询字符串（包含 w_rid）
pub fn sign_parameters(
    params: BTreeMap<String, String>,
    mixin_key: &str,
    wts: u64,
) -> String {
    let mut sorted = params;
    sorted.insert("wts".to_string(), wts.to_string());

    // 参数按 key 排序并 URL 编码
    let query = sorted
        .iter()
        .map(|(k, v)| format!("{}={}", k, urlencoding::encode(v)))
        .collect::<Vec<_>>()
        .join("&");

    // 拼接 mixin_key 并计算 MD5
    let to_sign = format!("{}{}", query, mixin_key);
    let w_rid = format!("{:x}", md5::compute(to_sign));

    // 添加 w_rid 参数
    format!("{}&w_rid={}", query, w_rid)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_get_mixin_key() {
        // 测试数据（模拟真实的 img_key 和 sub_key）
        let img_key = "7cd084941338484aae1ad9425b84077c";
        let sub_key = "4932caff0ff746eab6f01bf08b70ac45";

        let mixin_key = get_mixin_key(img_key, sub_key);

        // mixin_key 应该是 32 位
        assert_eq!(mixin_key.len(), 32);

        // 确保不是简单拼接
        assert_ne!(mixin_key, &format!("{}{}", img_key, sub_key)[..32]);
    }

    #[test]
    fn test_sign_parameters() {
        let mut params = BTreeMap::new();
        params.insert("keyword".to_string(), "告白气球".to_string());
        params.insert("page".to_string(), "1".to_string());

        let mixin_key = "test_key_12345678901234567890";
        let wts = 1234567890;

        let signed = sign_parameters(params, mixin_key, wts);

        // 应该包含原始参数
        assert!(signed.contains("keyword="));
        assert!(signed.contains("page=1"));

        // 应该包含 wts 和 w_rid
        assert!(signed.contains("wts=1234567890"));
        assert!(signed.contains("w_rid="));

        // w_rid 应该是 32 位 MD5
        let w_rid_part = signed.split("w_rid=").nth(1).unwrap();
        assert_eq!(w_rid_part.len(), 32);
    }

    #[test]
    fn test_sign_parameters_chinese() {
        let mut params = BTreeMap::new();
        params.insert("keyword".to_string(), "周杰伦".to_string());

        let mixin_key = "test_key";
        let wts = 1234567890;

        let signed = sign_parameters(params, mixin_key, wts);

        // 中文应该被 URL 编码
        assert!(signed.contains("%E5%91%A8%E6%9D%B0%E4%BC%A6"));
    }
}
