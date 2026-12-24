//! YouTube Atom feed 抓取與解析（不需要 Google API / API key）。
//!
//! Feed 格式：
//! - 頻道最新 15 支：`https://www.youtube.com/feeds/videos.xml?channel_id=UC...`
//! - 播放清單前 15 支：`https://www.youtube.com/feeds/videos.xml?playlist_id=PL...`
//! - 只看長片（排除 Shorts）：把 channel_id 的 `UC` 前綴換成 `UULF`
//!   當 playlist_id 用，見 [`feed_url_for_channel`]。

use std::collections::HashSet;
use std::sync::OnceLock;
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
            return format!(
                "https://www.youtube.com/feeds/videos.xml?playlist_id=UULF{}",
                percent_encode(rest)
            );
        }
    }
    format!(
        "https://www.youtube.com/feeds/videos.xml?channel_id={}",
        percent_encode(id)
    )
}

/// 由 playlist ID 組 feed URL（回傳清單順序前 15 支）。
pub fn feed_url_for_playlist(playlist_id: String) -> String {
    format!(
        "https://www.youtube.com/feeds/videos.xml?playlist_id={}",
        percent_encode(playlist_id.trim())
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
                            if is_valid_video_id(&v.video_id) {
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

    let agent = shared_agent();

    let mut all = Vec::new();
    let mut errors = Vec::new();
    for url in &feed_urls {
        match agent.get(url).set("User-Agent", FEED_USER_AGENT).call() {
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


/// 頻道搜尋候選（新增訂閱時讓使用者挑選）。
#[derive(Debug, Clone, PartialEq)]
pub struct ChannelCandidate {
    pub channel_id: String,
    pub title: String,
    /// 例如 `@PanSci`，抓不到時為空字串。
    pub handle: String,
    pub description: String,
    pub thumbnail_url: String,
    /// 例如 `123萬位訂閱者`，抓不到時為空字串。
    pub subscriber_text: String,
}

const FEED_USER_AGENT: &str = "flutter_rust_demo/0.1 (YouTube Atom feed reader)";
const BROWSER_USER_AGENT: &str = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) \
    AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36";
const MAX_CHANNEL_CANDIDATES: usize = 10;

/// 全行程共用的 HTTP client，讓 keep-alive 連線池與 TLS session 在多次請求間復用。
fn shared_agent() -> &'static ureq::Agent {
    static AGENT: OnceLock<ureq::Agent> = OnceLock::new();
    AGENT.get_or_init(|| {
        ureq::AgentBuilder::new()
            .timeout(Duration::from_secs(15))
            .build()
    })
}

/// 用頻道名稱或 `@handle` 搜尋頻道（不需要 Google API / API key）。
///
/// 作法：抓 YouTube 搜尋結果頁（`sp=EgIQAg%3D%3D` 為「頻道」篩選），
/// 解析頁面內嵌的 `ytInitialData` JSON 裡的 `channelRenderer`。
/// 這是非官方的頁面結構，YouTube 改版時可能失效；失效時使用者仍可
/// 手動貼 channel ID 或頻道網址新增。
///
/// `query` 以 `@` 開頭時先抓 `youtube.com/<handle>` 頻道頁解析 channel ID，
/// 成功回傳單一候選；失敗則退回一般搜尋。
pub fn search_channels(query: String) -> Result<Vec<ChannelCandidate>, String> {
    let query = query.trim();
    if query.is_empty() {
        return Ok(Vec::new());
    }

    let agent = shared_agent();

    if let Some(handle) = query.strip_prefix('@') {
        let handle = handle.trim().trim_end_matches('/');
        if !handle.is_empty() {
            if let Ok(candidate) = fetch_handle_candidate(agent, handle) {
                return Ok(vec![candidate]);
            }
            // handle 解析失敗就退回搜尋，讓使用者從候選清單挑。
        }
    }

    let url = format!(
        "https://www.youtube.com/results?search_query={}&sp=EgIQAg%3D%3D",
        percent_encode(query)
    );
    let html = fetch_html(agent, &url)?;
    Ok(parse_search_results(&html))
}

fn fetch_html(agent: &ureq::Agent, url: &str) -> Result<String, String> {
    agent
        .get(url)
        .set("User-Agent", BROWSER_USER_AGENT)
        .set("Accept-Language", "zh-TW,zh;q=0.9,en;q=0.8")
        .call()
        .map_err(|e| format!("抓取 YouTube 頁面失敗：{e}"))?
        .into_string()
        .map_err(|e| format!("讀取 YouTube 回應失敗：{e}"))
}

fn fetch_handle_candidate(
    agent: &ureq::Agent,
    handle: &str,
) -> Result<ChannelCandidate, String> {
    let url = format!("https://www.youtube.com/@{}", percent_encode(handle));
    let html = fetch_html(agent, &url)?;
    let channel_id = extract_channel_id_from_handle_page(&html)
        .ok_or_else(|| format!("無法從 @{handle} 頻道頁解析 channel ID"))?;
    Ok(ChannelCandidate {
        channel_id,
        title: extract_meta_content(&html, "og:title")
            .unwrap_or_else(|| format!("@{handle}")),
        handle: format!("@{handle}"),
        description: extract_meta_content(&html, "og:description").unwrap_or_default(),
        thumbnail_url: extract_meta_content(&html, "og:image").unwrap_or_default(),
        subscriber_text: String::new(),
    })
}

/// 從搜尋結果頁 HTML 解析頻道候選（純函式，可離線測試）。
/// 依 channel_id 去重，最多回傳 [`MAX_CHANNEL_CANDIDATES`] 個。
fn parse_search_results(html: &str) -> Vec<ChannelCandidate> {
    let Some(data) = extract_yt_initial_data(html) else {
        return Vec::new();
    };
    let mut candidates = Vec::new();
    let mut seen: HashSet<String> = HashSet::new();
    collect_channel_renderers(&data, &mut candidates, &mut seen);
    candidates
}

/// 取出頁面內嵌的 `ytInitialData` JSON。
fn extract_yt_initial_data(html: &str) -> Option<serde_json::Value> {
    let marker = html.find("ytInitialData")?;
    let rest = &html[marker..];
    let start = rest.find('{')?;
    // 只解析第一個 JSON 值，後面的 `;</script>` 等尾巴自動忽略。
    let mut stream =
        serde_json::Deserializer::from_str(&rest[start..]).into_iter::<serde_json::Value>();
    stream.next()?.ok()
}

fn collect_channel_renderers(
    value: &serde_json::Value,
    out: &mut Vec<ChannelCandidate>,
    seen: &mut HashSet<String>,
) {
    if out.len() >= MAX_CHANNEL_CANDIDATES {
        return;
    }
    match value {
        serde_json::Value::Object(map) => {
            if let Some(renderer) = map.get("channelRenderer") {
                if let Some(candidate) = parse_channel_renderer(renderer) {
                    if seen.insert(candidate.channel_id.clone()) {
                        out.push(candidate);
                    }
                }
            }
            for child in map.values() {
                collect_channel_renderers(child, out, seen);
                if out.len() >= MAX_CHANNEL_CANDIDATES {
                    return;
                }
            }
        }
        serde_json::Value::Array(items) => {
            for child in items {
                collect_channel_renderers(child, out, seen);
                if out.len() >= MAX_CHANNEL_CANDIDATES {
                    return;
                }
            }
        }
        _ => {}
    }
}

fn parse_channel_renderer(renderer: &serde_json::Value) -> Option<ChannelCandidate> {
    let channel_id = renderer.get("channelId")?.as_str()?.trim().to_string();
    if !is_valid_channel_id(&channel_id) {
        return None;
    }
    let title = text_of(renderer.get("title")).unwrap_or_default();
    let handle = renderer
        .pointer("/navigationEndpoint/browseEndpoint/canonicalBaseUrl")
        .and_then(|v| v.as_str())
        .map(|s| s.trim_start_matches('/').to_string())
        .unwrap_or_default();
    let thumbnail_url = renderer
        .pointer("/thumbnail/thumbnails")
        .and_then(|v| v.as_array())
        .and_then(|thumbs| thumbs.last())
        .and_then(|t| t.get("url"))
        .and_then(|v| v.as_str())
        .map(|url| {
            if let Some(rest) = url.strip_prefix("//") {
                format!("https://{rest}")
            } else {
                url.to_string()
            }
        })
        .unwrap_or_default();
    Some(ChannelCandidate {
        channel_id,
        title,
        handle,
        description: text_of(renderer.get("descriptionSnippet")).unwrap_or_default(),
        thumbnail_url,
        subscriber_text: text_of(renderer.get("subscriberCountText")).unwrap_or_default(),
    })
}

/// YouTube 文字節點有 `simpleText` 與 `runs[].text` 兩種形狀，都支援。
fn text_of(value: Option<&serde_json::Value>) -> Option<String> {
    let value = value?;
    if let Some(s) = value.get("simpleText").and_then(|v| v.as_str()) {
        return Some(s.to_string());
    }
    let runs = value.get("runs")?.as_array()?;
    let text: String = runs
        .iter()
        .filter_map(|run| run.get("text").and_then(|t| t.as_str()))
        .collect();
    if text.is_empty() {
        None
    } else {
        Some(text)
    }
}

/// 從 `@handle` 頻道頁 HTML 解析 channel ID（純函式，可離線測試）。
fn extract_channel_id_from_handle_page(html: &str) -> Option<String> {
    for marker in [
        "\"channelId\":\"",
        "\"externalId\":\"",
        "feeds/videos.xml?channel_id=",
    ] {
        let mut search_from = 0;
        while let Some(pos) = html[search_from..].find(marker) {
            let start = search_from + pos + marker.len();
            if let Some(id) = take_channel_id(&html[start..]) {
                return Some(id);
            }
            search_from = start;
        }
    }
    None
}

/// 檢查是否為合法的 11 字元 YouTube 影片 ID（ASCII 字母、數字、`-`、`_`）。
fn is_valid_video_id(id: &str) -> bool {
    id.len() == 11
        && id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
}

/// 檢查字串是否為合法的 YouTube channel ID（`UC` + 22 個 ASCII 字母/數字/`-`/`_`）。
fn is_valid_channel_id(s: &str) -> bool {
    let bytes = s.as_bytes();
    bytes.len() == 24
        && bytes.starts_with(b"UC")
        && bytes[2..]
            .iter()
            .all(|b| b.is_ascii_alphanumeric() || *b == b'-' || *b == b'_')
}

/// 取開頭的 `UC` + 22 個合法字元（共 24 字元）。
fn take_channel_id(s: &str) -> Option<String> {
    let id: String = s
        .chars()
        .take_while(|c| c.is_ascii_alphanumeric() || *c == '-' || *c == '_')
        .collect();
    if id.len() == 24 && id.starts_with("UC") {
        Some(id)
    } else {
        None
    }
}

fn extract_meta_content(html: &str, property: &str) -> Option<String> {
    let marker = format!("property=\"{property}\"");
    let pos = html.find(&marker)?;
    let rest = &html[pos..];
    let content_start = rest.find("content=\"")? + "content=\"".len();
    let rest = &rest[content_start..];
    let end = rest.find('"')?;
    let raw = &rest[..end];
    Some(
        raw.replace("&amp;", "&")
            .replace("&quot;", "\"")
            .replace("&#39;", "'")
            .replace("&lt;", "<")
            .replace("&gt;", ">"),
    )
}

fn percent_encode(s: &str) -> String {
    let mut out = String::new();
    for byte in s.bytes() {
        match byte {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                out.push(byte as char)
            }
            _ => out.push_str(&format!("%{byte:02X}")),
        }
    }
    out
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
    fn feed_urls_percent_encode_injected_query_characters() {
        let injected_channel = "UCaaaaaaaaaaaaaaaaaaaaaa&extra=marker";
        let injected_playlist = "PL123&extra=marker";

        let url_channel = feed_url_for_channel(injected_channel.to_string(), false);
        let url_channel_long = feed_url_for_channel(injected_channel.to_string(), true);
        let url_playlist = feed_url_for_playlist(injected_playlist.to_string());

        assert!(!url_channel.contains("&extra=marker"));
        assert!(!url_channel_long.contains("&extra=marker"));
        assert!(!url_playlist.contains("&extra=marker"));
        assert_eq!(
            url_channel,
            "https://www.youtube.com/feeds/videos.xml?channel_id=UCaaaaaaaaaaaaaaaaaaaaaa%26extra%3Dmarker"
        );
        assert_eq!(
            url_channel_long,
            "https://www.youtube.com/feeds/videos.xml?playlist_id=UULFaaaaaaaaaaaaaaaaaaaaaa%26extra%3Dmarker"
        );
        assert_eq!(
            url_playlist,
            "https://www.youtube.com/feeds/videos.xml?playlist_id=PL123%26extra%3Dmarker"
        );

        let tricky = "UCaaaaaaaaaaaaaaaaaaaaaa?a=1#frag with space";
        for url in [
            feed_url_for_channel(tricky.to_string(), false),
            feed_url_for_channel(tricky.to_string(), true),
            feed_url_for_playlist(tricky.to_string()),
        ] {
            let query = url.split_once('?').unwrap().1;
            assert!(!query.contains('&'));
            assert!(!query.contains('?'));
            assert!(!query.contains('#'));
            assert!(!query.chars().any(char::is_whitespace));
        }
    }

    #[test]
    fn valid_channel_id_checks_exact_format() {
        assert!(is_valid_channel_id("UCuHHKbwC0TWjeqxbqdO-N_g"));
        assert!(is_valid_channel_id("UCaaaaaaaaaaaaaaaaaaaaaa"));
        assert!(!is_valid_channel_id(""));
        assert!(!is_valid_channel_id("UCaaaaaaaaaaaaaaaaaaaaa")); // 23 chars
        assert!(!is_valid_channel_id("UCaaaaaaaaaaaaaaaaaaaaaaa")); // 25 chars
        assert!(!is_valid_channel_id("PLaaaaaaaaaaaaaaaaaaaaaa")); // wrong prefix
        assert!(!is_valid_channel_id(
            "UCaaaaaaaaaaaaaaaaaaaaaa&extra=marker"
        ));
        assert!(!is_valid_channel_id("UCaaaaaaaaaaaaaaaaaaaaa!"));
    }

    #[test]
    fn parse_channel_renderer_rejects_malformed_channel_ids() {
        let malformed = serde_json::json!({
            "channelId": "UCaaaaaaaaaaaaaaaaaaaaaa&extra=marker",
            "title": { "simpleText": "Injected" }
        });
        assert!(parse_channel_renderer(&malformed).is_none());

        let too_short = serde_json::json!({
            "channelId": "UC1234",
            "title": { "simpleText": "Short" }
        });
        assert!(parse_channel_renderer(&too_short).is_none());

        let wrong_prefix = serde_json::json!({
            "channelId": "PLaaaaaaaaaaaaaaaaaaaaaa",
            "title": { "simpleText": "Playlist" }
        });
        assert!(parse_channel_renderer(&wrong_prefix).is_none());

        let valid = serde_json::json!({
            "channelId": "UCuHHKbwC0TWjeqxbqdO-N_g",
            "title": { "simpleText": "PanSci" }
        });
        assert_eq!(
            parse_channel_renderer(&valid).map(|c| c.channel_id),
            Some("UCuHHKbwC0TWjeqxbqdO-N_g".to_string())
        );
    }

    const SEARCH_HTML: &str = r#"<html><head><script>var ytInitialData = {"contents":{"sectionListRenderer":{"contents":[{"itemSectionRenderer":{"contents":[
      {"channelRenderer":{"channelId":"UCuHHKbwC0TWjeqxbqdO-N_g","title":{"simpleText":"PanSci 泛科學"},"thumbnail":{"thumbnails":[{"url":"//yt3.ggpht.com/small.jpg"},{"url":"//yt3.ggpht.com/large.jpg"}]},"descriptionSnippet":{"runs":[{"text":"用科學"},{"text":"看世界"}]},"subscriberCountText":{"simpleText":"123萬位訂閱者"},"navigationEndpoint":{"browseEndpoint":{"canonicalBaseUrl":"/@PanSci"}}}},
      {"channelRenderer":{"channelId":"UCFtEEv80fQVKkD4h1PF-Xqw","title":{"runs":[{"text":"Microsoft"}]},"thumbnail":{"thumbnails":[{"url":"https://yt3.ggpht.com/ms.jpg"}]},"subscriberCountText":{"simpleText":"2.2M subscribers"},"navigationEndpoint":{"browseEndpoint":{"canonicalBaseUrl":"/@microsoft"}}}},
      {"channelRenderer":{"channelId":"UCuHHKbwC0TWjeqxbqdO-N_g","title":{"simpleText":"PanSci 泛科學（重複）"}}}
    ]}}]}}};</script></head></html>"#;

    #[test]
    fn parse_search_results_dedupes_and_extracts_fields() {
        let candidates = parse_search_results(SEARCH_HTML);
        assert_eq!(candidates.len(), 2, "duplicate channelId should be deduped");

        let pansci = &candidates[0];
        assert_eq!(pansci.channel_id, "UCuHHKbwC0TWjeqxbqdO-N_g");
        assert_eq!(pansci.title, "PanSci 泛科學");
        assert_eq!(pansci.handle, "@PanSci");
        assert_eq!(pansci.description, "用科學看世界");
        assert_eq!(pansci.thumbnail_url, "https://yt3.ggpht.com/large.jpg");
        assert_eq!(pansci.subscriber_text, "123萬位訂閱者");

        let microsoft = &candidates[1];
        assert_eq!(microsoft.channel_id, "UCFtEEv80fQVKkD4h1PF-Xqw");
        assert_eq!(microsoft.title, "Microsoft");
        assert_eq!(microsoft.handle, "@microsoft");
        assert_eq!(microsoft.description, "");
    }

    #[test]
    fn parse_search_results_without_initial_data_is_empty() {
        assert!(parse_search_results("<html>no data</html>").is_empty());
    }

    #[test]
    fn extract_channel_id_from_handle_page_variants() {
        let by_channel_id =
            r#"<script>{"channelId":"UCuHHKbwC0TWjeqxbqdO-N_g","title":"PanSci"}</script>"#;
        assert_eq!(
            extract_channel_id_from_handle_page(by_channel_id).as_deref(),
            Some("UCuHHKbwC0TWjeqxbqdO-N_g")
        );

        let by_external_id = r#"<script>{"externalId":"UCFtEEv80fQVKkD4h1PF-Xqw"}</script>"#;
        assert_eq!(
            extract_channel_id_from_handle_page(by_external_id).as_deref(),
            Some("UCFtEEv80fQVKkD4h1PF-Xqw")
        );

        let by_feed_link = r#"<link rel="alternate" type="application/rss+xml" href="https://www.youtube.com/feeds/videos.xml?channel_id=UCuHHKbwC0TWjeqxbqdO-N_g">"#;
        assert_eq!(
            extract_channel_id_from_handle_page(by_feed_link).as_deref(),
            Some("UCuHHKbwC0TWjeqxbqdO-N_g")
        );

        assert_eq!(extract_channel_id_from_handle_page("<html></html>"), None);
    }

    #[test]
    fn percent_encode_query() {
        assert_eq!(percent_encode("泛科學"), "%E6%B3%9B%E7%A7%91%E5%AD%B8");
        assert_eq!(percent_encode("a b&c"), "a%20b%26c");
    }

    /// 實打 YouTube 搜尋（需要網路，預設略過）：
    /// `cargo test search_channels_live -- --ignored --nocapture`
    #[test]
    #[ignore]
    fn search_channels_live() {
        let candidates = search_channels("泛科學".to_string()).expect("live search");
        for c in &candidates {
            println!("{} {} {}", c.channel_id, c.title, c.handle);
        }
        assert!(
            candidates
                .iter()
                .any(|c| c.channel_id == "UCuHHKbwC0TWjeqxbqdO-N_g"),
            "PanSci should be among candidates: {candidates:?}"
        );
    }

    #[test]
    fn fetch_with_no_urls_is_empty() {
        assert_eq!(fetch_videos(vec![], String::new()).unwrap().len(), 0);
    }

    #[test]
    fn parse_feed_validates_video_ids() {
        let valid_xml = r#"<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns:yt="http://www.youtube.com/xml/schemas/2015" xmlns="http://www.w3.org/2005/Atom">
  <entry>
    <yt:videoId>  abcDEF12345  </yt:videoId>
    <title>Valid Trimmed Video</title>
  </entry>
  <entry>
    <yt:videoId>aB_12-34_xy</yt:videoId>
    <title>Valid Hyphen Underscore Video</title>
  </entry>
</feed>"#
            .to_string();
        let videos = parse_feed(valid_xml).expect("parse ok");
        assert_eq!(videos.len(), 2);
        assert_eq!(videos[0].video_id, "abcDEF12345");
        assert_eq!(
            videos[0].url,
            "https://www.youtube.com/watch?v=abcDEF12345"
        );
        assert_eq!(videos[1].video_id, "aB_12-34_xy");
        assert_eq!(
            videos[1].url,
            "https://www.youtube.com/watch?v=aB_12-34_xy"
        );
    }

    #[test]
    fn parse_feed_drops_malformed_video_ids() {
        let injected_xml = r#"<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns:yt="http://www.youtube.com/xml/schemas/2015" xmlns="http://www.w3.org/2005/Atom">
  <entry>
    <yt:videoId>abcDEF12345&amp;extra=marker#frag</yt:videoId>
    <title>Test Video</title>
  </entry>
</feed>"#
            .to_string();
        let videos = parse_feed(injected_xml).expect("parse ok");
        assert!(videos.is_empty());

        let invalid_cases = [
            "",
            "short12345",
            "tooLong12345",
            "abcDEF12345#frag",
            "abcDE 12345",
            "abcDE/12345",
            "abcDE?12345",
            "abcDE&amp;12345",
            "abcDEF1234一",
        ];

        for bad_id in invalid_cases {
            let xml = format!(
                r#"<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns:yt="http://www.youtube.com/xml/schemas/2015" xmlns="http://www.w3.org/2005/Atom">
  <entry>
    <yt:videoId>{bad_id}</yt:videoId>
    <title>Bad Video</title>
  </entry>
  <entry>
    <yt:videoId>abcDEF12345</yt:videoId>
    <title>Good Video</title>
  </entry>
</feed>"#
            );
            let parsed = parse_feed(xml).expect("parse ok");
            assert_eq!(
                parsed.len(),
                1,
                "malformed videoId `{bad_id}` should be dropped without failing valid entries"
            );
            assert_eq!(parsed[0].video_id, "abcDEF12345");
        }
    }

    type HeaderList = Vec<(String, String)>;

    struct KeepAliveTestServer {
        url: String,
        accepted_connections: std::sync::Arc<std::sync::atomic::AtomicUsize>,
        request_headers: std::sync::Arc<std::sync::Mutex<Vec<HeaderList>>>,
        handle: Option<std::thread::JoinHandle<()>>,
    }

    impl KeepAliveTestServer {
        fn start(body: &'static str, content_type: &'static str, expected_requests: usize) -> Self {
            use std::io::{BufRead, BufReader, Write};
            use std::net::TcpListener;
            use std::sync::atomic::{AtomicUsize, Ordering};
            use std::sync::{Arc, Mutex};

            let listener = TcpListener::bind("127.0.0.1:0").expect("bind loopback");
            let addr = listener.local_addr().expect("local addr");
            let accepted_connections = Arc::new(AtomicUsize::new(0));
            let request_headers = Arc::new(Mutex::new(Vec::new()));

            let connections_clone = Arc::clone(&accepted_connections);
            let headers_clone = Arc::clone(&request_headers);

            let handle = std::thread::spawn(move || {
                let mut served = 0;
                while served < expected_requests {
                    let (stream, _) = match listener.accept() {
                        Ok(pair) => pair,
                        Err(_) => break,
                    };
                    connections_clone.fetch_add(1, Ordering::SeqCst);
                    let _ = stream.set_read_timeout(Some(Duration::from_secs(5)));
                    let mut writer = stream.try_clone().expect("clone stream");
                    let mut reader = BufReader::new(stream);

                    while served < expected_requests {
                        let mut request_line = String::new();
                        match reader.read_line(&mut request_line) {
                            Ok(0) | Err(_) => break,
                            Ok(_) => {}
                        }

                        let mut headers = Vec::new();
                        loop {
                            let mut line = String::new();
                            match reader.read_line(&mut line) {
                                Ok(0) | Err(_) => break,
                                Ok(_) => {
                                    let trimmed = line.trim_end_matches(['\r', '\n']);
                                    if trimmed.is_empty() {
                                        break;
                                    }
                                    if let Some((name, value)) = trimmed.split_once(':') {
                                        headers.push((
                                            name.trim().to_ascii_lowercase(),
                                            value.trim().to_string(),
                                        ));
                                    }
                                }
                            }
                        }

                        headers_clone.lock().unwrap().push(headers);

                        let response = format!(
                            "HTTP/1.1 200 OK\r\nContent-Type: {content_type}\r\nContent-Length: {}\r\nConnection: keep-alive\r\n\r\n{body}",
                            body.len()
                        );
                        writer
                            .write_all(response.as_bytes())
                            .expect("write response");
                        writer.flush().expect("flush response");
                        served += 1;
                    }
                }
            });

            Self {
                url: format!("http://{addr}/test"),
                accepted_connections,
                request_headers,
                handle: Some(handle),
            }
        }

        fn join(mut self) -> (usize, Vec<HeaderList>) {
            if let Some(handle) = self.handle.take() {
                handle.join().expect("server thread finished cleanly");
            }
            let connections = self
                .accepted_connections
                .load(std::sync::atomic::Ordering::SeqCst);
            let headers = self.request_headers.lock().unwrap().clone();
            (connections, headers)
        }
    }

    #[test]
    fn fetch_videos_reuses_keep_alive_connection_across_calls() {
        let server = KeepAliveTestServer::start(SAMPLE, "application/atom+xml", 2);

        let first = fetch_videos(vec![server.url.clone()], String::new()).expect("first fetch");
        let second = fetch_videos(vec![server.url.clone()], String::new()).expect("second fetch");
        assert_eq!(first.len(), 2);
        assert_eq!(second.len(), 2);

        let (connections, headers) = server.join();
        assert_eq!(
            connections, 1,
            "consecutive fetch_videos calls should reuse a single pooled TCP connection"
        );
        assert_eq!(headers.len(), 2);
        for req_headers in &headers {
            let user_agents: Vec<&str> = req_headers
                .iter()
                .filter(|(k, _)| k == "user-agent")
                .map(|(_, v)| v.as_str())
                .collect();
            assert_eq!(user_agents, vec![FEED_USER_AGENT]);
        }
    }

    #[test]
    fn fetch_html_reuses_shared_agent_and_sets_browser_headers() {
        let server = KeepAliveTestServer::start(SEARCH_HTML, "text/html; charset=utf-8", 2);

        let first = fetch_html(shared_agent(), &server.url).expect("first html fetch");
        let second = fetch_html(shared_agent(), &server.url).expect("second html fetch");
        assert_eq!(first, SEARCH_HTML);
        assert_eq!(second, SEARCH_HTML);

        let (connections, headers) = server.join();
        assert_eq!(
            connections, 1,
            "consecutive fetch_html calls should reuse a single pooled TCP connection"
        );
        assert_eq!(headers.len(), 2);
        for req_headers in &headers {
            let user_agents: Vec<&str> = req_headers
                .iter()
                .filter(|(k, _)| k == "user-agent")
                .map(|(_, v)| v.as_str())
                .collect();
            assert_eq!(user_agents, vec![BROWSER_USER_AGENT]);

            let accept_langs: Vec<&str> = req_headers
                .iter()
                .filter(|(k, _)| k == "accept-language")
                .map(|(_, v)| v.as_str())
                .collect();
            assert_eq!(accept_langs, vec!["zh-TW,zh;q=0.9,en;q=0.8"]);
        }
    }
}
