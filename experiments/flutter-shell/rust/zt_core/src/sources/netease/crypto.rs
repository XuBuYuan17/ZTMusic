//! 网易云 WEAPI 请求体加密。纯计算，不发请求，便于用已知值向量单测。
//!
//! 协议实现取自 RustMusic（Apache-2.0）`src-tauri/src/netease/crypto.rs`，
//! 署名与改动说明见 [`super`] 模块文档与仓库根 `THIRD_PARTY_NOTICES.md`。

use std::sync::LazyLock;
use std::time::{SystemTime, UNIX_EPOCH};

use aes::cipher::generic_array::GenericArray;
use aes::cipher::{BlockEncrypt, KeyInit};
use num_bigint::BigUint;

const WEAPI_PRESET: &[u8; 16] = b"0CoJUm6Qyw8W8jud";
const WEAPI_IV: &[u8; 16] = b"0102030405060708";
const WEAPI_RSA_E_HEX: &str = "010001";
const WEAPI_RSA_N_HEX: &str = "e0b509f6259df8642dbc35662901477df22677ec152b5ff68ace615bb7b725152b3ab17a876aea8a5aa76d2e417629ec4ee341f56135fccf695280104e0312ecbda92557c93870114af6c9d05c4f7f0c3685b7a46bee255932575cce10b424d813cfe4875d3e82047b97ddef52741d546b8e289dc6935b3ece0462db0a22b8e7";

/// 官方 Web 端生成 salt 用的字符表，顺序不能改：服务端虽然不校验字集，
/// 但保持与参考实现一致可以避免风控按 salt 熵分布做识别。
const SECRET_CHARSET: &[u8] = b"poiuytrewqasdfghjklmnbvcxzQWERTYUIOPASDFGHJKLZXCVBNM0123456789";

/// 常量位数的模数/指数只在首次用到时解析一次。
static RSA_E: LazyLock<BigUint> = LazyLock::new(|| {
    BigUint::from_bytes_be(&hex::decode(WEAPI_RSA_E_HEX).expect("static RSA exponent"))
});
static RSA_N: LazyLock<BigUint> = LazyLock::new(|| {
    BigUint::from_bytes_be(&hex::decode(WEAPI_RSA_N_HEX).expect("static RSA modulus"))
});

/// AES-128-CBC + PKCS7，手写链接（`c_i = E(p_i XOR c_{i-1})`），
/// 这样只依赖 `aes` 一个 crate，不必再拉 `cbc`。
fn aes_cbc_encrypt(key: &[u8; 16], iv: &[u8; 16], data: &[u8]) -> Vec<u8> {
    let cipher = aes::Aes128::new(GenericArray::from_slice(key));
    let mut padded = data.to_vec();
    let pad = 16 - (padded.len() % 16);
    padded.resize(padded.len() + pad, pad as u8);
    let mut prev = *iv;
    let mut out = Vec::with_capacity(padded.len());
    for chunk in padded.chunks_mut(16) {
        for (byte, mask) in chunk.iter_mut().zip(prev.iter()) {
            *byte ^= mask;
        }
        let mut block = GenericArray::clone_from_slice(chunk);
        cipher.encrypt_block(&mut block);
        prev.copy_from_slice(&block);
        out.extend_from_slice(&block);
    }
    out
}

fn b64_encode(data: &[u8]) -> String {
    use base64::Engine;
    base64::engine::general_purpose::STANDARD.encode(data)
}

/// 裸 RSA（无填充，平台约定如此）：明文按字节逆序读成大整数，输出大写 HEX。
fn rsa_encrypt_hex(secret: &[u8]) -> String {
    let reversed: Vec<u8> = secret.iter().rev().copied().collect();
    let cipher = BigUint::from_bytes_be(&reversed).modpow(&RSA_E, &RSA_N);
    padded_hex_upper(&cipher, 128)
}

/// `to_bytes_be()` 会吃掉前导零，而服务端按固定 128 字节（256 个 HEX 字符）解析，
/// 所以密文必须补到定宽。约 1/256 的 salt 会命中这条路径，不补就是偶发的「莫名 400」。
fn padded_hex_upper(value: &BigUint, byte_width: usize) -> String {
    let hex = hex::encode_upper(value.to_bytes_be());
    format!("{hex:0>width$}", width = byte_width * 2)
}

/// 表单值转义。weapi 只需要转义 base64 里的 `+ / =`，等价于「非字母数字全转义」，
/// 手写十几行即可，不必为此把 `percent-encoding` 提成直接依赖。
fn form_encode(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for ch in s.chars() {
        if ch.is_ascii_alphanumeric() {
            out.push(ch);
            continue;
        }
        let mut buf = [0u8; 4];
        for byte in ch.encode_utf8(&mut buf).as_bytes() {
            out.push_str(&format!("%{byte:02X}"));
        }
    }
    out
}

/// 取 16 字节熵源。`getrandom` 在 Windows/Linux/Android 上不会失败，
/// 真要失败（受限沙箱）退回时间戳熵——盐值熵变差但协议仍然可用，
/// 这里不 panic 也不硬编码固定 salt。
pub fn random_secret() -> [u8; 16] {
    let mut entropy = [0u8; 16];
    if getrandom::getrandom(&mut entropy).is_err() {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        entropy = nanos.to_le_bytes();
    }
    let mut secret = [0u8; 16];
    for (slot, byte) in secret.iter_mut().zip(entropy.iter()) {
        *slot = SECRET_CHARSET[(*byte as usize) % SECRET_CHARSET.len()];
    }
    secret
}

/// 两轮 AES-CBC 后得到的表单字段：`(params, encSecKey)`。`params` 已完成表单转义，
/// 可直接拼进 `params=<params>&encSecKey=<encSecKey>`。
pub fn weapi_encrypt(payload: &str, secret: &[u8; 16]) -> (String, String) {
    let first = b64_encode(&aes_cbc_encrypt(WEAPI_PRESET, WEAPI_IV, payload.as_bytes()));
    let second = b64_encode(&aes_cbc_encrypt(secret, WEAPI_IV, first.as_bytes()));
    (form_encode(&second), rsa_encrypt_hex(secret))
}

/// 生成 `params=...&encSecKey=...` 形式的请求体。
pub fn weapi_body(payload: &str) -> String {
    weapi_body_with_secret(payload, &random_secret())
}

pub fn weapi_body_with_secret(payload: &str, secret: &[u8; 16]) -> String {
    let (params, enc_sec_key) = weapi_encrypt(payload, secret);
    format!("params={params}&encSecKey={enc_sec_key}")
}

#[cfg(test)]
mod tests {
    use super::*;

    /// 已知值向量由 Node `crypto` + BigInt 的另一套实现生成
    /// （`aes-128-cbc` 默认 PKCS7 填充），用来钉住移植的正确性：
    /// 加密链一旦写错，服务端只会回一个含糊的 400，靠真机很难定位。
    struct Vector {
        name: &'static str,
        payload: &'static str,
        secret: &'static str,
        first_b64: &'static str,
        second_b64: &'static str,
        enckey: &'static str,
        body: &'static str,
    }

    const VECTORS: &[Vector] = &[
        Vector {
            name: "empty_object",
            payload: "{}",
            secret: "1234567890abcdef",
            first_b64: "O2O2Ra1D9ZP4VizNG8v1+A==",
            second_b64: "CJ9nwh9vGhBcbkvf1NtSIMqjerruTAC4Tse48xq099w=",
            enckey: "BC05A756CB87B1A2674EFDA9E90A27D641DCBBE2E6B7BE3B61193E47315C298183D409578AC80502BD441D82BF1611D6D9238BCAF64794D096417B726373FDD8CF4A9E9D31D198D6D785FFA3D0A2E8C621B4D6C019FABE0CA6F3A815D9F2A4875A0BCAB968F331F394566E1162603ED1DD002AA89B47FD8DCBC77D2C6976EFED",
            body: "params=CJ9nwh9vGhBcbkvf1NtSIMqjerruTAC4Tse48xq099w%3D&encSecKey=BC05A756CB87B1A2674EFDA9E90A27D641DCBBE2E6B7BE3B61193E47315C298183D409578AC80502BD441D82BF1611D6D9238BCAF64794D096417B726373FDD8CF4A9E9D31D198D6D785FFA3D0A2E8C621B4D6C019FABE0CA6F3A815D9F2A4875A0BCAB968F331F394566E1162603ED1DD002AA89B47FD8DCBC77D2C6976EFED",
        },
        Vector {
            name: "search_cjk",
            payload: "{\"s\":\"夜曲\",\"type\":1,\"offset\":0,\"limit\":30,\"total\":true}",
            secret: "pCoUMFu4JtICVpmA",
            first_b64: "LwxbF4QX7OxVJ9pdRzvhAmw807jzz5tw0XDB37heW7eyRaE7rJBq72LLNnrxtMo0hfPULltrrwsyMJZpuO9NUg==",
            second_b64: "DH3pUeq7w+y12M4JZFKl2gBvQs0CDqnxgL9cCyewyzIJTfFcE1PWdEoxDw5xdv6QBa5JZFsTgaG4i0yRsjSF1qcYMthUfx8f7M/A5il8bjI/rgf+9h8KOs3cMvmE+huS",
            enckey: "DAAE3143A072CD31B3CD7AFC6119E35E2CC95BBB7E9232D00771582AA57CF084D28BFF23F9C1D50B7AA4AE81B6A1587FA61260A7D844FCE5D1D37D8B1C458DC2B1EB262B4529AA4081EC45DDD4341F921B8F309C682BAAE59741BA01927245A4CD5164516499E790FA0AC07B8107B8F77A5CA7C37FA0F74EF40AAF2445DF3E5E",
            body: "params=DH3pUeq7w%2By12M4JZFKl2gBvQs0CDqnxgL9cCyewyzIJTfFcE1PWdEoxDw5xdv6QBa5JZFsTgaG4i0yRsjSF1qcYMthUfx8f7M%2FA5il8bjI%2Frgf%2B9h8KOs3cMvmE%2BhuS&encSecKey=DAAE3143A072CD31B3CD7AFC6119E35E2CC95BBB7E9232D00771582AA57CF084D28BFF23F9C1D50B7AA4AE81B6A1587FA61260A7D844FCE5D1D37D8B1C458DC2B1EB262B4529AA4081EC45DDD4341F921B8F309C682BAAE59741BA01927245A4CD5164516499E790FA0AC07B8107B8F77A5CA7C37FA0F74EF40AAF2445DF3E5E",
        },
        Vector {
            name: "long_hex_like",
            payload: "{\"ids\":\"[194380]\",\"level\":\"exhigh\",\"encodeType\":\"flac\",\"csrf_token\":\"\"}",
            secret: "ZmFrZVNlY3JldDE2",
            first_b64: "BXJgkc28IFo6fC/XuzapqBHBcSOL3a33lC6G/gSGUN3k0GQueWazFeu1wXOrNs4KxLcBvLfc6x1OX3dro37GVOf6TyvOJijoNGZ8C9KyxLY=",
            second_b64: "ExTE9Cu9qWPKElSjqIXNORXm9oUnGGfpN6jsVBhPqaORysA203kmwJhCLeTsp1oXgsgKjEMHoUt2tlQsMnkUfRnGsrAvVZsnRea7ZtxvdAL/uCjaUs5bZ+q482TQKpxz6HIa6+gEMO4/ig68msgVzw==",
            enckey: "30E0BD9C8483E63A82175FF365328621BA8643E604A8783BE1F10D4FA057AC00265A72AC345FB9CDD32722927AB510D7EEBC796CD608971319992E90368351C5A8AF5F8EA993883EAEDF50761B719AE88C0DA6CF548EFF66FA653FAC07A582617E62DF4C25FE1E5CFC11888CE197E59FCF177730F012650415CE9BF5DD033743",
            body: "params=ExTE9Cu9qWPKElSjqIXNORXm9oUnGGfpN6jsVBhPqaORysA203kmwJhCLeTsp1oXgsgKjEMHoUt2tlQsMnkUfRnGsrAvVZsnRea7ZtxvdAL%2FuCjaUs5bZ%2Bq482TQKpxz6HIa6%2BgEMO4%2Fig68msgVzw%3D%3D&encSecKey=30E0BD9C8483E63A82175FF365328621BA8643E604A8783BE1F10D4FA057AC00265A72AC345FB9CDD32722927AB510D7EEBC796CD608971319992E90368351C5A8AF5F8EA993883EAEDF50761B719AE88C0DA6CF548EFF66FA653FAC07A582617E62DF4C25FE1E5CFC11888CE197E59FCF177730F012650415CE9BF5DD033743",
        },
    ];

    #[test]
    fn weapi_matches_reference_vectors() {
        for v in VECTORS {
            let secret: [u8; 16] = v.secret.as_bytes().try_into().expect("16-byte test secret");
            let first = b64_encode(&aes_cbc_encrypt(
                WEAPI_PRESET,
                WEAPI_IV,
                v.payload.as_bytes(),
            ));
            assert_eq!(
                first, v.first_b64,
                "first-round AES-CBC mismatch for {}",
                v.name
            );
            let second = b64_encode(&aes_cbc_encrypt(&secret, WEAPI_IV, first.as_bytes()));
            assert_eq!(
                second, v.second_b64,
                "second-round AES-CBC mismatch for {}",
                v.name
            );
            assert_eq!(
                rsa_encrypt_hex(&secret),
                v.enckey,
                "RSA encSecKey mismatch for {}",
                v.name
            );
            assert_eq!(
                weapi_body_with_secret(v.payload, &secret),
                v.body,
                "body mismatch for {}",
                v.name
            );
            // 拆分形态（params / encSecKey）与整串 body 必须一致
            let (params, enc_sec_key) = weapi_encrypt(v.payload, &secret);
            assert_eq!(params, form_encode(v.second_b64));
            assert_eq!(enc_sec_key, v.enckey);
            assert_eq!(format!("params={params}&encSecKey={enc_sec_key}"), v.body);
        }
    }

    #[test]
    fn form_encode_escapes_only_alphanumerics() {
        assert_eq!(form_encode("abcXYZ0189"), "abcXYZ0189");
        assert_eq!(form_encode("a+b/c=d"), "a%2Bb%2Fc%3Dd");
        // 非 ASCII 走 UTF-8 逐字节转义，不能按 char 截断
        assert_eq!(form_encode("曲"), "%E6%9B%B2");
    }

    #[test]
    fn enckey_is_padded_to_128_bytes() {
        // 短密文（约 1/256 概率）必须补到定宽，否则服务端按 128 字节解析会失败
        let padded = padded_hex_upper(&BigUint::from(0x1234u32), 128);
        assert_eq!(padded.chars().count(), 256);
        assert!(padded.starts_with('0'));
        assert!(padded.ends_with("1234"));
        let key = rsa_encrypt_hex(b"pCoUMFu4JtICVpmA");
        assert_eq!(key.chars().count(), 256);
        assert!(key
            .chars()
            .all(|c| c.is_ascii_hexdigit() && !c.is_ascii_lowercase()));
    }

    #[test]
    fn random_secret_uses_official_charset() {
        for _ in 0..256 {
            let secret = random_secret();
            assert_eq!(secret.len(), 16);
            assert!(
                secret.iter().all(|b| SECRET_CHARSET.contains(b)),
                "secret {secret:?} escaped the charset"
            );
        }
    }

    #[test]
    fn random_secret_is_not_constant() {
        let set: std::collections::HashSet<[u8; 16]> = (0..16).map(|_| random_secret()).collect();
        assert!(
            set.len() >= 15,
            "salt generator looks deterministic: {set:?}"
        );
    }

    #[test]
    fn weapi_body_uses_random_secret_and_is_well_formed() {
        let body = weapi_body("{\"s\":\"x\"}");
        let (params_part, key_part) = body.split_once("&encSecKey=").expect("both fields");
        assert!(params_part.starts_with("params="));
        assert_eq!(
            key_part.chars().count(),
            256,
            "encSecKey is fixed-width 256 hex"
        );
        assert!(key_part.chars().all(|c| c.is_ascii_hexdigit()));
        // 两次生成使用不同 salt，密文也应不同（极端碰撞概率可忽略）
        assert_ne!(body, weapi_body("{\"s\":\"x\"}"));
    }
}
