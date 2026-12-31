//! 回退换源用的文本归一化。
//!
//! 跨源的标题/艺人书写差异很大（全半角、括号后缀、艺人顺序、分隔符），
//! 所以匹配键必须比"字符串相等"宽容，但也不能宽容到把不同歌认成同一首——
//! 因此标题与艺人分开归一，时长再单独卡阈值。

/// 回退换源允许的最大时长差（毫秒）。
pub const MAX_DURATION_DIFF_MS: i64 = 3_000;

/// 去掉括号及其内容：各源习惯在标题后挂 (Live)（正式版）【DJ版】 等后缀。
/// 只移除**配对成功**的括号段；未闭合的左括号不能把后面的正文一起吞掉
/// （`unmatched_brackets_do_not_swallow_the_rest` 就是守这条的）。
fn strip_brackets(text: &str) -> String {
    let chars: Vec<char> = text.chars().collect();
    let mut removed = vec![false; chars.len()];
    let mut opens: Vec<usize> = Vec::new();
    for (i, ch) in chars.iter().enumerate() {
        match ch {
            '(' | '（' | '[' | '【' | '{' | '｛' => {
                opens.push(i);
                removed[i] = true;
            }
            ')' | '）' | ']' | '】' | '}' | '｝' => {
                removed[i] = true;
                if let Some(start) = opens.pop() {
                    for j in start..=i {
                        removed[j] = true;
                    }
                }
            }
            _ => {}
        }
    }
    chars
        .iter()
        .enumerate()
        .filter(|(i, _)| !removed[*i])
        .map(|(_, ch)| *ch)
        .collect()
}

/// 只保留字母数字（含中日韩），丢掉标点、符号与空白。
fn keep_alnum_lower(text: &str) -> String {
    text.chars()
        .filter(|c| c.is_alphanumeric())
        .flat_map(|c| c.to_lowercase())
        .collect()
}

pub fn normalize_title(title: &str) -> String {
    keep_alnum_lower(&strip_brackets(title))
}

/// 艺人按各自归一后排序拼接，避免 "A / B" 与 "B、A" 认成两首歌。
pub fn normalize_artists(artists: &[String]) -> String {
    let mut parts: Vec<String> = artists
        .iter()
        .map(|a| keep_alnum_lower(a))
        .filter(|a| !a.is_empty())
        .collect();
    parts.sort();
    parts.join("\u{1}")
}

/// 标题与艺人**都**一致才算同一首。只靠标题会把同名翻唱互相串起来。
pub fn same_track(a: &TrackMetaLike<'_>, b: &TrackMetaLike<'_>) -> bool {
    if normalize_title(a.title) != normalize_title(b.title) {
        return false;
    }
    if normalize_artists(a.artists) != normalize_artists(b.artists) {
        return false;
    }
    (a.duration_ms - b.duration_ms).abs() <= MAX_DURATION_DIFF_MS
}

/// 为 `same_track` 提供不依赖完整 TrackMeta 的入参形态，测试里更好构造。
pub struct TrackMetaLike<'a> {
    pub title: &'a str,
    pub artists: &'a [String],
    pub duration_ms: i64,
}

impl<'a> From<&'a crate::sources::types::TrackMeta> for TrackMetaLike<'a> {
    fn from(m: &'a crate::sources::types::TrackMeta) -> Self {
        TrackMetaLike {
            title: &m.title,
            artists: &m.artists,
            duration_ms: m.duration_ms,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn s(v: &[&str]) -> Vec<String> {
        v.iter().map(|x| x.to_string()).collect()
    }

    #[test]
    fn bracketed_suffixes_are_ignored() {
        for suffix in [" (Live)", "（正式版）", "【DJ版】", " [explicit]"] {
            let a = normalize_title(&format!("江南{suffix}"));
            assert_eq!(
                a,
                normalize_title("江南"),
                "suffix {suffix} must not change the key"
            );
        }
    }

    #[test]
    fn punctuation_case_and_spacing_are_folded() {
        assert_eq!(
            normalize_title("Hello, World!"),
            normalize_title("hello  world")
        );
        assert_eq!(normalize_title("《稻香》"), normalize_title("稻香"));
    }

    #[test]
    fn cjk_survives_normalization() {
        assert_eq!(normalize_title("晴天"), "晴天");
        assert!(
            !normalize_title("晴天").is_empty(),
            "CJK must not be filtered away"
        );
    }

    #[test]
    fn artist_order_does_not_matter() {
        assert_eq!(
            normalize_artists(&s(&["A", "B"])),
            normalize_artists(&s(&["B", "A"]))
        );
        assert_ne!(
            normalize_artists(&s(&["A"])),
            normalize_artists(&s(&["A", "B"]))
        );
    }

    #[test]
    fn unmatched_brackets_do_not_swallow_the_rest() {
        // 未闭合的左括号不能把后面的正文全部吃掉
        assert_eq!(normalize_title("稻香 (live"), "稻香live");
    }

    #[test]
    fn duration_window_is_three_seconds() {
        let base = TrackMetaLike {
            title: "X",
            artists: &s(&["Y"]),
            duration_ms: 200_000,
        };
        let within = TrackMetaLike {
            title: "x",
            artists: &s(&["y"]),
            duration_ms: 200_000 + MAX_DURATION_DIFF_MS,
        };
        let beyond = TrackMetaLike {
            title: "x",
            artists: &s(&["y"]),
            duration_ms: 200_000 + MAX_DURATION_DIFF_MS + 1,
        };
        assert!(
            same_track(&base, &within),
            "exactly 3s apart must still match"
        );
        assert!(!same_track(&base, &beyond), "3s + 1ms must not match");
    }

    #[test]
    fn same_title_different_artist_is_not_a_match() {
        let a = TrackMetaLike {
            title: "翻唱",
            artists: &s(&["甲"]),
            duration_ms: 100,
        };
        let b = TrackMetaLike {
            title: "翻唱",
            artists: &s(&["乙"]),
            duration_ms: 100,
        };
        assert!(
            !same_track(&a, &b),
            "title alone must not be enough to switch sources"
        );
    }

    #[test]
    fn nested_and_mixed_brackets_are_removed_together() {
        assert_eq!(normalize_title("歌 (Live [2024])"), "歌");
        assert_eq!(normalize_title("歌（电影《主题曲》）"), "歌");
        // 只有右括号时只丢符号，不吞正文；未闭合左括号只丢左括号本身
        assert_eq!(normalize_title("a)b"), "ab");
        assert_eq!(normalize_title("a(b"), "ab");
    }

    #[test]
    fn empty_artists_and_empty_fields_are_stable() {
        assert_eq!(normalize_artists(&[]), "");
        assert_eq!(normalize_artists(&s(&["", " ", "!!!"])), "");
        assert_eq!(normalize_title(""), "");
        // 都缺艺人时不算匹配失败之外的意外：标题一致即由时长裁定
        let a = TrackMetaLike {
            title: "歌",
            artists: &[],
            duration_ms: 1_000,
        };
        let b = TrackMetaLike {
            title: "歌 (Live)",
            artists: &[],
            duration_ms: 1_500,
        };
        assert!(same_track(&a, &b));
    }
}
