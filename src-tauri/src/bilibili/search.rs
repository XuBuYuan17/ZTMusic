/**
 * Bilibili 搜索与重排模块
 *
 * 参考 bili-music 实现（MIT License, Copyright 2026 Jmiao11）
 *
 * 搜索策略：
 * 1. 调用 B 站搜索 API
 * 2. 本地重排序（覆盖率 + 时长 + 精确短语 + 位次）
 * 3. 过滤教学、教程等无关视频
 */

use serde::{Deserialize, Serialize};

/// 搜索视频结果
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SearchVideo {
    pub bvid: String,
    pub title: String,
    pub author: String,
    pub duration: i64, // 秒
    pub play: i64,     // 播放量
}

/// 负面关键词（过滤教学、教程类视频）
const NEGATIVE_KEYWORDS: &[&str] = &[
    "教学", "教程", "乐评", "解说", "解析", "讲解", "教会",
    "一节课", "保姆级", "零基础入门",
];

/// 检查标题是否包含负面关键词
fn has_negative_keywords(title: &str) -> bool {
    let lower = title.to_lowercase();
    NEGATIVE_KEYWORDS.iter().any(|&keyword| lower.contains(keyword))
}

/// 计算搜索覆盖率（关键词在标题中的覆盖比例）
fn calculate_coverage(query: &str, title: &str) -> f64 {
    let query_lower = query.to_lowercase();
    let title_lower = title.to_lowercase();

    let query_chars: Vec<char> = query_lower.chars().collect();
    let title_chars: Vec<char> = title_lower.chars().collect();

    if query_chars.is_empty() {
        return 0.0;
    }

    let mut matched = 0;
    for qc in &query_chars {
        if title_chars.contains(qc) {
            matched += 1;
        }
    }

    matched as f64 / query_chars.len() as f64
}

/// 计算时长合理性分数
/// 歌曲通常在 2-10 分钟，过短或过长可能不是完整歌曲
fn calculate_duration_score(duration: i64) -> f64 {
    if duration < 60 {
        0.3 // 太短（<1 分钟）
    } else if duration <= 600 {
        1.0 // 正常（1-10 分钟）
    } else if duration <= 1800 {
        0.7 // 较长（10-30 分钟）
    } else {
        0.3 // 太长（>30 分钟）
    }
}

/// 计算精确短语匹配分数
fn calculate_exact_phrase_score(query: &str, title: &str) -> f64 {
    let query_lower = query.to_lowercase();
    let title_lower = title.to_lowercase();

    if title_lower.contains(&query_lower) {
        1.0
    } else {
        0.0
    }
}

/// 搜索结果重排
///
/// 参考 bili-music 的评分算法：
/// - 覆盖率：60%
/// - 时长合理性：20%
/// - 精确短语：15%
/// - 原始位次：5%
pub fn rerank_search_results(query: &str, mut videos: Vec<SearchVideo>) -> Vec<SearchVideo> {
    // 过滤负面关键词
    videos.retain(|v| !has_negative_keywords(&v.title));

    // 计算分数并排序
    let mut scored: Vec<(SearchVideo, f64)> = videos
        .into_iter()
        .enumerate()
        .map(|(index, video)| {
            let coverage = calculate_coverage(query, &video.title);
            let duration_score = calculate_duration_score(video.duration);
            let exact_phrase = calculate_exact_phrase_score(query, &video.title);
            let position_score = 1.0 - (index as f64 / 100.0).min(1.0);

            let total_score = coverage * 0.6
                + duration_score * 0.2
                + exact_phrase * 0.15
                + position_score * 0.05;

            (video, total_score)
        })
        .collect();

    // 按分数降序排序
    scored.sort_by(|a, b| b.1.partial_cmp(&a.1).unwrap_or(std::cmp::Ordering::Equal));

    // 返回排序后的视频列表
    scored.into_iter().map(|(video, _)| video).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_negative_keywords() {
        assert!(has_negative_keywords("告白气球 教学"));
        assert!(has_negative_keywords("钢琴教程"));
        assert!(!has_negative_keywords("告白气球 - 周杰伦"));
    }

    #[test]
    fn test_coverage() {
        let coverage = calculate_coverage("告白气球", "告白气球 - 周杰伦");
        assert!(coverage > 0.8);

        let coverage = calculate_coverage("告白气球", "完全无关的标题");
        assert!(coverage < 0.5);
    }

    #[test]
    fn test_duration_score() {
        assert_eq!(calculate_duration_score(30), 0.3);  // 太短
        assert_eq!(calculate_duration_score(180), 1.0); // 正常
        assert_eq!(calculate_duration_score(1200), 0.7); // 较长
        assert_eq!(calculate_duration_score(3600), 0.3); // 太长
    }

    #[test]
    fn test_exact_phrase() {
        assert_eq!(calculate_exact_phrase_score("告白气球", "告白气球 官方MV"), 1.0);
        assert_eq!(calculate_exact_phrase_score("告白气球", "白气球"), 0.0);
    }
}
