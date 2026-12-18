//! YouTube Atom feed 抓取與解析（不需要 Google API / API key）。
//!
//! Feed 格式：
//! - 頻道最新 15 支：`https://www.youtube.com/feeds/videos.xml?channel_id=UC...`
//! - 播放清單前 15 支：`https://www.youtube.com/feeds/videos.xml?playlist_id=PL...`
//! - 只看長片（排除 Shorts）：把 channel_id 的 `UC` 前綴換成 `UULF`
//!   當 playlist_id 用，見 [`feed_url_for_channel`]。

use std::collections::HashSet;
use std::time::Duration;

use quick_xml::events::Event;
use quick_xml::Reader;

/// 一支影片（對應 Atom feed 的一個 `<entry>`）。
#[derive(Debug, Clone, PartialEq)]
pub struct Video {
    pub video_id: String,
    pub title: String,
    pub channel_id: String,
    pub channel_name: String,
    /// RFC 3339 字串，例如 `2026-12-17T10:00:00+00:00`。
    pub published: String,
    pub thumbnail_url: String,
    pub description: String,
    /// `media:statistics views`，feed 沒給時為 `None`。
    pub view_count: Option<i64>,
    /// `media:starRating count`（評分人數，近似按讚數），沒給時為 `None`。
    pub like_count: Option<i64>,
    /// `https://www.youtube.com/watch?v=<video_id>`
    pub url: String,
}

/// 由 channel ID 組 feed URL。`long_only = true` 時用 UULF 播放清單排除 Shorts。
pub fn feed_url_for_channel(channel_id: String, long_only: bool) -> String {
    let id = channel_id.trim();
    if long_only {
        if let Some(rest) = id.strip_prefix("UC") {
            return format!("https://www.youtube.com/feeds/videos.xml?playlist_id=UULF{rest}");
        }
    }
    format!("https://www.youtube.com/feeds/videos.xml?channel_id={id}")
}

/// 由 playlist ID 組 feed URL（回傳清單順序前 15 支）。
pub fn feed_url_for_playlist(playlist_id: String) -> String {
    format!(
        "https://www.youtube.com/feeds/videos.xml?playlist_id={}",
        playlist_id.trim()
    )
}

/// 解析一份 Atom XML，回傳其中的影片（保持 feed 原始順序）。
pub fn parse_feed(xml: String) -> Result<Vec<Video>, String> {
    let mut reader = Reader::from_str(&xml);
    reader.config_mut().trim_text(false);

    let mut videos = Vec::new();
    let mut current: Option<Video> = None;
    // 目前所在的文字元素（local name），例如 title / published / name。
    let mut text_tag: Option<String> = None;
    // 是否在 <entry> 的 <author> 裡（區分 feed 層級與 entry 層級的 name）。
    let mut in_author = false;
    let mut buf = Vec::new();

    loop {
        match reader.read_event_into(&mut buf) {
            Ok(Event::Start(e)) => {
                let name = local_name(e.name().as_ref());
                match name.as_str() {
                    "entry" => {
                        current = Some(Video {
                            video_id: String::new(),
                            title: String::new(),
                            channel_id: String::new(),
                            channel_name: String::new(),
                            published: String::new(),
                            thumbnail_url: String::new(),
                            description: String::new(),
                            view_count: None,
                            like_count: None,
                            url: String::new(),
                        });
                    }
                    "author" => in_author = true,
                    "thumbnail" => {
                        if let Some(v) = current.as_mut() {
                            if let Some(url) = attr(&e, b"url") {
                                v.thumbnail_url = url;
                            }
                        }
                    }
                    "statistics" => {
                        if let Some(v) = current.as_mut() {
                            v.view_count = attr(&e, b"views").and_then(|s| s.parse().ok());
                        }
                    }
                    "starRating" => {
                        if let Some(v) = current.as_mut() {
                            v.like_count = attr(&e, b"count").and_then(|s| s.parse().ok());
                        }
                    }
                    _ => {}
                }
                if current.is_some() {
                    // 保留完整名稱（含前綴），才能區分 <title> 與 <media:title>。
                    text_tag = Some(String::from_utf8_lossy(e.name().as_ref()).into_owned());
                }
            }
            Ok(Event::Empty(e)) => {
                let name = local_name(e.name().as_ref());
                if let Some(v) = current.as_mut() {
                    match name.as_str() {
                        "thumbnail" => {
                            if let Some(url) = attr(&e, b"url") {
                                v.thumbnail_url = url;
                            }
                        }
                        "statistics" => {
                            v.view_count = attr(&e, b"views").and_then(|s| s.parse().ok());
                        }
                        "starRating" => {
                            v.like_count = attr(&e, b"count").and_then(|s| s.parse().ok());
                        }
                        _ => {}
                    }
                }
            }
            Ok(Event::Text(e)) => {
                if let (Some(v), Some(tag)) = (current.as_mut(), text_tag.as_deref()) {
                    let decoded = e.decode().unwrap_or_default();
                    let text = quick_xml::escape::unescape(&decoded)
                        .map(|t| t.into_owned())
                        .unwrap_or_else(|_| decoded.into_owned());
                    append_text(v, tag, in_author, &text);
                }
            }
            Ok(Event::GeneralRef(e)) => {
                // &amp; 之類的 entity 會被切成獨立事件，要補回去。
                if let (Some(v), Some(tag)) = (current.as_mut(), text_tag.as_deref()) {
                    let name = e.decode().unwrap_or_default();
                    let text = match name.as_ref() {
                        "amp" => "&".to_string(),
                        "lt" => "<".to_string(),
                        "gt" => ">".to_string(),
                        "quot" => "\"".to_string(),
                        "apos" => "'".to_string(),
                        other => other
                            .strip_prefix("#x")
                            .and_then(|h| u32::from_str_radix(h, 16).ok())
                            .or_else(|| other.strip_prefix('#').and_then(|d| d.parse().ok()))
                            .and_then(char::from_u32)
                            .map(|c| c.to_string())
                            .unwrap_or_default(),
                    };
                    append_text(v, tag, in_author, &text);
                }
            }
            Ok(Event::End(e)) => {
                let name = local_name(e.name().as_ref());
                match name.as_str() {
                    "entry" => {
                        if let Some(mut v) = current.take() {
                            v.video_id = v.video_id.trim().to_string();
                            v.title = v.title.trim().to_string();
                            v.channel_id = v.channel_id.trim().to_string();
                            v.channel_name = v.channel_name.trim().to_string();
                            v.published = v.published.trim().to_string();
                            v.description = v.description.trim().to_string();
                            if !v.video_id.is_empty() {
                                v.url =
                                    format!("https://www.youtube.com/watch?v={}", v.video_id);
                                videos.push(v);
                            }
                        }
                        text_tag = None;
                    }
                    "author" => in_author = false,
                    _ => {}
                }
                if text_tag.as_deref() == Some(name.as_str()) {
                    text_tag = None;
                }
            }
            Ok(Event::Eof) => break,
            Err(err) => return Err(format!("XML 解析失敗：{err}")),
            _ => {}
        }
        buf.clear();
    }

    Ok(videos)
}

/// 合併多份清單：依 videoId 去重、關鍵字過濾（標題/頻道/簡介，不分大小寫）、
/// 依 published 由新到舊排序。`keyword` 為空字串表示不過濾。
pub fn merge_and_filter(videos: Vec<Video>, keyword: String) -> Vec<Video> {
    let keyword = keyword.trim().to_lowercase();
    let mut seen: HashSet<String> = HashSet::new();
    let mut out: Vec<Video> = Vec::new();

    for v in videos {
        if !seen.insert(v.video_id.clone()) {
            continue;
        }
        if !keyword.is_empty()
            && !v.title.to_lowercase().contains(&keyword)
            && !v.channel_name.to_lowercase().contains(&keyword)
            && !v.description.to_lowercase().contains(&keyword)
        {
            continue;
        }
        out.push(v);
    }

    // published 是 RFC 3339（同為 +00:00），字串排序即時間排序。
    out.sort_by(|a, b| b.published.cmp(&a.published));
    out
}

/// 抓取多個 feed URL、合併並過濾。單一 feed 失敗不影響其他 feed；
/// 全部失敗時才回傳錯誤（附各 feed 的失敗原因）。
pub fn fetch_videos(feed_urls: Vec<String>, keyword: String) -> Result<Vec<Video>, String> {
    if feed_urls.is_empty() {
        return Ok(Vec::new());
    }

    let agent = ureq::AgentBuilder::new()
        .timeout(Duration::from_secs(15))
        .user_agent("flutter_rust_demo/0.1 (YouTube Atom feed reader)")
        .build();

    let mut all = Vec::new();
    let mut errors = Vec::new();
    for url in &feed_urls {
        match agent.get(url).call() {
            Ok(resp) => match resp.into_string() {
                Ok(xml) => match parse_feed(xml) {
                    Ok(mut videos) => all.append(&mut videos),
                    Err(e) => errors.push(format!("{url}: {e}")),
                },
                Err(e) => errors.push(format!("{url}: 讀取回應失敗：{e}")),
            },
            Err(e) => errors.push(format!("{url}: {e}")),
        }
    }

    if all.is_empty() && !errors.is_empty() {
        return Err(format!("所有 feed 都抓取失敗：\n{}", errors.join("\n")));
    }
    Ok(merge_and_filter(all, keyword))
}


fn append_text(v: &mut Video, tag: &str, in_author: bool, text: &str) {
    // 文字可能被 entity 切成多個事件，所以 append 累積，entry 結束時再 trim。
    match tag {
        "yt:videoId" => v.video_id.push_str(text),
        "yt:channelId" => v.channel_id.push_str(text),
        "title" => v.title.push_str(text),
        "published" => v.published.push_str(text),
        "media:description" => v.description.push_str(text),
        "name" if in_author => v.channel_name.push_str(text),
        _ => {}
    }
}

fn local_name(name: &[u8]) -> String {
    let s = String::from_utf8_lossy(name);
    match s.rsplit_once(':') {
        Some((_, local)) => local.to_string(),
        None => s.into_owned(),
    }
}

fn attr(e: &quick_xml::events::BytesStart<'_>, key: &[u8]) -> Option<String> {
    e.attributes()
        .flatten()
        .find(|a| a.key.as_ref() == key)
        .and_then(|a| a.unescape_value().ok())
        .map(|v| v.into_owned())
}

#[cfg(test)]
mod tests {
    use super::*;

    const SAMPLE: &str = include_str!("../../tests/fixtures/sample_feed.xml");

    #[test]
    fn parse_sample_feed() {
        let videos = parse_feed(SAMPLE.to_string()).expect("parse ok");
        assert_eq!(videos.len(), 2);

        let first = &videos[0];
        assert_eq!(first.video_id, "abcDEF12345");
        assert_eq!(first.title, "黑洞 & 時間膨脹");
        assert_eq!(first.channel_id, "UCuHHKbwC0TWjeqxbqdO-N_g");
        assert_eq!(first.channel_name, "PanSci 泛科學");
        assert_eq!(first.published, "2026-12-17T10:00:00+00:00");
        assert_eq!(
            first.thumbnail_url,
            "https://i.ytimg.com/vi/abcDEF12345/hqdefault.jpg"
        );
        assert_eq!(first.description, "用相對論解釋黑洞附近的時間。");
        assert_eq!(first.view_count, Some(56789));
        assert_eq!(first.like_count, Some(1234));
        assert_eq!(first.url, "https://www.youtube.com/watch?v=abcDEF12345");

        // 第二支沒有 starRating，like_count 應為 None。
        assert_eq!(videos[1].view_count, Some(100));
        assert_eq!(videos[1].like_count, None);
    }

    #[test]
    fn merge_dedupes_sorts_and_filters() {
        let videos = parse_feed(SAMPLE.to_string()).unwrap();
        let mut doubled = videos.clone();
        doubled.extend(videos);

        let merged = merge_and_filter(doubled.clone(), String::new());
        assert_eq!(merged.len(), 2);
        // 新到舊：2026-12-18 的 Azure 在前。
        assert_eq!(merged[0].video_id, "xyzXYZ98765");

        let filtered = merge_and_filter(doubled, "azure".to_string());
        assert_eq!(filtered.len(), 1);
        assert_eq!(filtered[0].video_id, "xyzXYZ98765");

        let by_channel = merge_and_filter(
            parse_feed(SAMPLE.to_string()).unwrap(),
            "泛科學".to_string(),
        );
        assert_eq!(by_channel.len(), 2);
    }

    #[test]
    fn feed_urls() {
        assert_eq!(
            feed_url_for_channel("UCuHHKbwC0TWjeqxbqdO-N_g".to_string(), false),
            "https://www.youtube.com/feeds/videos.xml?channel_id=UCuHHKbwC0TWjeqxbqdO-N_g"
        );
        assert_eq!(
            feed_url_for_channel("UCuHHKbwC0TWjeqxbqdO-N_g".to_string(), true),
            "https://www.youtube.com/feeds/videos.xml?playlist_id=UULFuHHKbwC0TWjeqxbqdO-N_g"
        );
        assert_eq!(
            feed_url_for_playlist("PL123".to_string()),
            "https://www.youtube.com/feeds/videos.xml?playlist_id=PL123"
        );
    }

    #[test]
    fn fetch_with_no_urls_is_empty() {
        assert_eq!(fetch_videos(vec![], String::new()).unwrap().len(), 0);
    }
}
