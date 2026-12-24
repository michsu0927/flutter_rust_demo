//! YouTube Atom feed 抓取與解析（不需要 Google API / API key）。
//!
//! Feed 格式：
//! - 頻道最新 15 支：`https://www.youtube.com/feeds/videos.xml?channel_id=UC...`
//! - 播放清單前 15 支：`https://www.youtube.com/feeds/videos.xml?playlist_id=PL...`
//! - 只看長片（排除 Shorts）：把 channel_id 的 `UC` 前綴換成 `UULF`
//!   當 playlist_id 用，見 [`feed_url_for_channel`]。

use std::collections::HashSet;
use std::sync::atomic::{AtomicUsize, Ordering};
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
                                v.thumbnail_url = sanitize_thumbnail_url(&url);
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
                                v.thumbnail_url = sanitize_thumbnail_url(&url);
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

const YOUTUBE_HOST: &str = "www.youtube.com";
const YOUTUBE_FEED_PATH: &str = "/feeds/videos.xml";
const MAX_HTML_REDIRECTS: usize = 3;

fn validate_youtube_origin(raw: &str) -> Result<url::Url, String> {
    let parsed = url::Url::parse(raw).map_err(|e| format!("無效的 URL：{e}"))?;
    if parsed.scheme() != "https" {
        return Err(format!("僅允許 https 協定，收到：{}", parsed.scheme()));
    }
    if !parsed.username().is_empty() || parsed.password().is_some() {
        return Err("URL 不可包含認證資訊".to_string());
    }
    match parsed.host() {
        Some(url::Host::Domain(host)) if host == YOUTUBE_HOST => {}
        _ => {
            return Err(format!(
                "僅允許 {YOUTUBE_HOST} 主機，收到：{}",
                parsed.host_str().unwrap_or("<empty>")
            ));
        }
    }
    if parsed.port().is_some() {
        return Err("URL 不可指定自訂埠號".to_string());
    }
    Ok(parsed)
}

fn validate_youtube_feed_url(raw: &str) -> Result<url::Url, String> {
    let parsed = validate_youtube_origin(raw)?;
    if parsed.path() != YOUTUBE_FEED_PATH {
        return Err(format!(
            "僅允許 {YOUTUBE_FEED_PATH} 路徑，收到：{}",
            parsed.path()
        ));
    }
    if parsed.fragment().is_some() {
        return Err("Feed URL 不可包含 fragment".to_string());
    }
    let query = parsed
        .query()
        .ok_or_else(|| "Feed URL 缺少查詢參數".to_string())?;
    let Some((key, value)) = query.split_once('=') else {
        return Err("Feed URL 查詢參數格式無效".to_string());
    };
    if key != "channel_id" && key != "playlist_id" {
        return Err(format!(
            "Feed URL 僅允許 channel_id 或 playlist_id 參數，收到：{key}"
        ));
    }
    if value.is_empty()
        || !value
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
    {
        return Err("Feed URL 的 ID 參數無效".to_string());
    }
    Ok(parsed)
}

fn resolve_youtube_redirect(current: &url::Url, location: &str) -> Result<url::Url, String> {
    let next = current
        .join(location)
        .map_err(|e| format!("無效的重導向目標：{e}"))?;
    validate_youtube_origin(next.as_str())
}

fn fetch_feed_with_agent(agent: &ureq::Agent, url: &str) -> Result<Vec<Video>, String> {
    let resp = agent
        .get(url)
        .set("User-Agent", FEED_USER_AGENT)
        .call()
        .map_err(|e| format!("{e}"))?;
    let status = resp.status();
    if (300..400).contains(&status) {
        return Err(format!("拒絕 HTTP 重導向回應（狀態碼 {status}）"));
    }
    if !(200..300).contains(&status) {
        return Err(format!("非預期的 HTTP 狀態碼：{status}"));
    }
    let xml = resp
        .into_string()
        .map_err(|e| format!("讀取回應失敗：{e}"))?;
    parse_feed(xml)
}

const MAX_CONCURRENT_FEED_FETCHES: usize = 8;

/// 平行抓取已驗證的 feed URL（上限 MAX_CONCURRENT_FEED_FETCHES 個 worker），
/// 結果依輸入順序回傳。驗證由呼叫端（fetch_videos）先完成。
fn fetch_feeds_parallel(
    agent: &ureq::Agent,
    feed_urls: &[String],
) -> Vec<Result<Vec<Video>, String>> {
    let fetch_one = |url: &String| {
        fetch_feed_with_agent(agent, url).map_err(|e| format!("{url}: {e}"))
    };
    if feed_urls.len() <= 1 {
        return feed_urls.iter().map(fetch_one).collect();
    }
    let next_index = AtomicUsize::new(0);
    let worker_count = feed_urls.len().min(MAX_CONCURRENT_FEED_FETCHES);
    let mut ordered: Vec<Option<Result<Vec<Video>, String>>> =
        (0..feed_urls.len()).map(|_| None).collect();
    std::thread::scope(|scope| {
        let handles: Vec<_> = (0..worker_count)
            .map(|_| {
                scope.spawn(|| {
                    let mut local = Vec::new();
                    loop {
                        let idx = next_index.fetch_add(1, Ordering::Relaxed);
                        let Some(url) = feed_urls.get(idx) else { break };
                        local.push((idx, fetch_one(url)));
                    }
                    local
                })
            })
            .collect();
        for handle in handles {
            match handle.join() {
                Ok(results) => {
                    for (idx, result) in results {
                        ordered[idx] = Some(result);
                    }
                }
                Err(_) => {
                    for slot in ordered.iter_mut().filter(|slot| slot.is_none()) {
                        *slot = Some(Err("feed fetch worker panicked".to_string()));
                    }
                }
            }
        }
    });
    ordered
        .into_iter()
        .map(|slot| slot.unwrap_or_else(|| Err("feed URL was not processed".to_string())))
        .collect()
}

/// 抓取多個 feed URL、合併並過濾。單一 feed 失敗不影響其他 feed；
/// 全部失敗時才回傳錯誤（附各 feed 的失敗原因）。
pub fn fetch_videos(feed_urls: Vec<String>, keyword: String) -> Result<Vec<Video>, String> {
    fetch_videos_impl(feed_urls, keyword, true)
}

fn fetch_videos_impl(
    feed_urls: Vec<String>,
    keyword: String,
    validate_urls: bool,
) -> Result<Vec<Video>, String> {
    if feed_urls.is_empty() {
        return Ok(Vec::new());
    }
    let agent = shared_agent();
    let mut errors = Vec::new();
    let mut validated_urls = Vec::new();
    for url in &feed_urls {
        if validate_urls {
            match validate_youtube_feed_url(url) {
                Ok(parsed) => validated_urls.push(parsed.to_string()),
                Err(e) => errors.push(format!("{url}: {e}")),
            }
        } else {
            validated_urls.push(url.clone());
        }
    }
    let mut all = Vec::new();
    for result in fetch_feeds_parallel(agent, &validated_urls) {
        match result {
            Ok(mut videos) => all.append(&mut videos),
            Err(e) => errors.push(e),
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
/// 停用自動重導向（`.redirects(0)`），由呼叫端明確驗證重導向目標。
fn shared_agent() -> &'static ureq::Agent {
    static AGENT: OnceLock<ureq::Agent> = OnceLock::new();
    AGENT.get_or_init(|| {
        ureq::AgentBuilder::new()
            .timeout(Duration::from_secs(15))
            .redirects(0)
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
    let initial = validate_youtube_origin(url)?;
    fetch_html_inner(agent, initial)
}

fn fetch_html_inner(agent: &ureq::Agent, mut current: url::Url) -> Result<String, String> {
    for hop in 0..=MAX_HTML_REDIRECTS {
        let resp = agent
            .get(current.as_str())
            .set("User-Agent", BROWSER_USER_AGENT)
            .set("Accept-Language", "zh-TW,zh;q=0.9,en;q=0.8")
            .call()
            .map_err(|e| format!("抓取 YouTube 頁面失敗：{e}"))?;
        let status = resp.status();
        if (300..400).contains(&status) {
            if hop == MAX_HTML_REDIRECTS {
                return Err(format!(
                    "YouTube 頁面重導向次數超過上限（{MAX_HTML_REDIRECTS}）"
                ));
            }
            let location = resp.header("location").ok_or_else(|| {
                format!("YouTube 重導向回應缺少 Location 標頭（狀態碼 {status}）")
            })?;
            current = resolve_youtube_redirect(&current, location)?;
            continue;
        }
        if !(200..300).contains(&status) {
            return Err(format!("抓取 YouTube 頁面失敗：非預期狀態碼 {status}"));
        }
        return resp
            .into_string()
            .map_err(|e| format!("讀取 YouTube 回應失敗：{e}"));
    }
    Err(format!(
        "YouTube 頁面重導向次數超過上限（{MAX_HTML_REDIRECTS}）"
    ))
}

fn fetch_handle_candidate(
    agent: &ureq::Agent,
    handle: &str,
) -> Result<ChannelCandidate, String> {
    let url = format!("https://www.youtube.com/@{}", percent_encode(handle));
    let html = fetch_html(agent, &url)?;
    parse_handle_page_candidate(&html, handle)
}

fn parse_handle_page_candidate(html: &str, handle: &str) -> Result<ChannelCandidate, String> {
    let channel_id = extract_channel_id_from_handle_page(html)
        .ok_or_else(|| format!("無法從 @{handle} 頻道頁解析 channel ID"))?;
    Ok(ChannelCandidate {
        channel_id,
        title: extract_meta_content(html, "og:title")
            .unwrap_or_else(|| format!("@{handle}")),
        handle: format!("@{handle}"),
        description: extract_meta_content(html, "og:description").unwrap_or_default(),
        thumbnail_url: extract_meta_content(html, "og:image")
            .map(|url| sanitize_thumbnail_url(&url))
            .unwrap_or_default(),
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
        .map(sanitize_thumbnail_url)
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

const TRUSTED_THUMBNAIL_HOST_SUFFIXES: [&str; 3] =
    [".ytimg.com", ".ggpht.com", ".googleusercontent.com"];

/// 驗證並正規化縮圖 URL：
/// - 將 protocol-relative `//...` 轉成 `https://...`
/// - 只允許 `https://` scheme，拒絕 userinfo (`@`)、反斜線、控制字元與非 443 port
/// - 只允許 YouTube 圖片 CDN 網域（`.ytimg.com` / `.ggpht.com` / `.googleusercontent.com`）
///
/// 不合法時回傳空字串，避免前端自動發起未驗證的網路請求。
fn sanitize_thumbnail_url(raw: &str) -> String {
    let trimmed = raw.trim();
    if trimmed.is_empty()
        || trimmed
            .bytes()
            .any(|b| b <= 0x20 || b == 0x7F)
    {
        return String::new();
    }

    let normalized = if let Some(rest) = trimmed.strip_prefix("//") {
        format!("https://{rest}")
    } else if trimmed.len() >= 8 && trimmed[..8].eq_ignore_ascii_case("https://") {
        format!("https://{}", &trimmed[8..])
    } else {
        return String::new();
    };

    let after_scheme = &normalized["https://".len()..];
    let auth_end = after_scheme
        .find(['/', '?', '#'])
        .unwrap_or(after_scheme.len());
    let authority = &after_scheme[..auth_end];
    if authority.is_empty() || authority.contains('@') || authority.contains('\\') {
        return String::new();
    }

    let host_part = match authority.split_once(':') {
        Some((host, "443")) => host,
        Some(_) => return String::new(),
        None => authority,
    };

    let host = host_part.to_ascii_lowercase();
    if is_trusted_thumbnail_host(&host) {
        normalized
    } else {
        String::new()
    }
}

fn is_trusted_thumbnail_host(host: &str) -> bool {
    if !TRUSTED_THUMBNAIL_HOST_SUFFIXES
        .iter()
        .any(|suffix| host.ends_with(suffix))
    {
        return false;
    }
    let mut label_count = 0usize;
    for label in host.split('.') {
        if label.is_empty()
            || label.starts_with('-')
            || label.ends_with('-')
            || !label
                .bytes()
                .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-')
        {
            return false;
        }
        label_count += 1;
    }
    label_count >= 3
}

fn extract_meta_content(html: &str, property: &str) -> Option<String> {
    let bytes = html.as_bytes();
    let mut i = 0;
    while i + 5 < bytes.len() {
        if bytes[i] == b'<'
            && bytes[i + 1..i + 5].eq_ignore_ascii_case(b"meta")
            && bytes[i + 5].is_ascii_whitespace()
        {
            let tag_start = i + 5;
            let mut j = tag_start;
            let mut quote: Option<u8> = None;
            let mut tag_end = None;
            while j < bytes.len() {
                let b = bytes[j];
                match quote {
                    Some(q) if b == q => quote = None,
                    Some(_) => {}
                    None if b == b'"' || b == b'\'' => quote = Some(b),
                    None if b == b'>' => {
                        tag_end = Some(j);
                        break;
                    }
                    None => {}
                }
                j += 1;
            }
            let Some(end) = tag_end else {
                break;
            };
            if let Some(content) = extract_meta_tag_content(&html[tag_start..end], property) {
                return Some(unescape_html_attr(content));
            }
            i = end + 1;
        } else {
            i += 1;
        }
    }
    None
}

fn extract_meta_tag_content<'a>(tag_attrs: &'a str, target_property: &str) -> Option<&'a str> {
    let bytes = tag_attrs.as_bytes();
    let mut i = 0;
    let mut matched_property = false;
    let mut content: Option<&'a str> = None;

    while i < bytes.len() {
        while i < bytes.len() && (bytes[i].is_ascii_whitespace() || bytes[i] == b'/') {
            i += 1;
        }
        if i >= bytes.len() {
            break;
        }
        let name_start = i;
        while i < bytes.len()
            && !bytes[i].is_ascii_whitespace()
            && bytes[i] != b'='
            && bytes[i] != b'/'
        {
            i += 1;
        }
        let name = &tag_attrs[name_start..i];
        while i < bytes.len() && bytes[i].is_ascii_whitespace() {
            i += 1;
        }
        let value = if i < bytes.len() && bytes[i] == b'=' {
            i += 1;
            while i < bytes.len() && bytes[i].is_ascii_whitespace() {
                i += 1;
            }
            if i < bytes.len() && (bytes[i] == b'"' || bytes[i] == b'\'') {
                let q = bytes[i];
                i += 1;
                let val_start = i;
                while i < bytes.len() && bytes[i] != q {
                    i += 1;
                }
                let val = &tag_attrs[val_start..i];
                if i < bytes.len() {
                    i += 1;
                }
                Some(val)
            } else {
                let val_start = i;
                while i < bytes.len() && !bytes[i].is_ascii_whitespace() && bytes[i] != b'/' {
                    i += 1;
                }
                Some(&tag_attrs[val_start..i])
            }
        } else {
            None
        };

        if let Some(val) = value {
            if name.eq_ignore_ascii_case("property") && val == target_property {
                matched_property = true;
            } else if name.eq_ignore_ascii_case("content") {
                content = Some(val);
            }
        }
    }

    if matched_property {
        content
    } else {
        None
    }
}

fn unescape_html_attr(raw: &str) -> String {
    raw.replace("&amp;", "&")
        .replace("&quot;", "\"")
        .replace("&#39;", "'")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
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

    fn feed_xml(video_id: &str, title: &str, published: &str) -> String {
        format!(
            r#"<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns:yt="http://www.youtube.com/xml/schemas/2015" xmlns:media="http://search.yahoo.com/mrss/" xmlns="http://www.w3.org/2005/Atom">
  <entry>
    <yt:videoId>{video_id}</yt:videoId>
    <yt:channelId>UC_test_channel_00000001</yt:channelId>
    <title>{title}</title>
    <author><name>Test Channel</name></author>
    <published>{published}</published>
    <media:group>
      <media:description>desc {video_id}</media:description>
    </media:group>
  </entry>
</feed>"#
        )
    }

    struct MockHttpServer {
        base_url: String,
        max_in_flight: std::sync::Arc<AtomicUsize>,
        handle: Option<std::thread::JoinHandle<()>>,
    }

    impl MockHttpServer {
        fn start<F>(expected_requests: usize, responder: F) -> Self
        where
            F: Fn(&str) -> (u16, String, Duration) + Send + Sync + 'static,
        {
            use std::io::{BufRead, BufReader, Write};
            use std::net::TcpListener;
            use std::sync::Arc;

            let listener = TcpListener::bind("127.0.0.1:0").expect("bind local test server");
            let addr = listener.local_addr().expect("local addr");
            let in_flight = Arc::new(AtomicUsize::new(0));
            let max_in_flight = Arc::new(AtomicUsize::new(0));
            let max_in_flight_bg = Arc::clone(&max_in_flight);
            let responder = Arc::new(responder);

            let handle = std::thread::spawn(move || {
                let mut workers = Vec::with_capacity(expected_requests);
                for _ in 0..expected_requests {
                    let (mut stream, _) = listener.accept().expect("accept connection");
                    let in_flight = Arc::clone(&in_flight);
                    let max_in_flight = Arc::clone(&max_in_flight_bg);
                    let responder = Arc::clone(&responder);

                    workers.push(std::thread::spawn(move || {
                        let mut request_line = String::new();
                        {
                            let mut reader = BufReader::new(&mut stream);
                            let _ = reader.read_line(&mut request_line);
                            // Drain remaining HTTP request headers.
                            let mut line = String::new();
                            while reader.read_line(&mut line).unwrap_or(0) > 0 {
                                if line == "\r\n" || line == "\n" {
                                    break;
                                }
                                line.clear();
                            }
                        }

                        let path = request_line
                            .split_whitespace()
                            .nth(1)
                            .unwrap_or("/")
                            .to_string();

                        let current = in_flight.fetch_add(1, Ordering::SeqCst) + 1;
                        max_in_flight.fetch_max(current, Ordering::SeqCst);

                        let (status, body, delay) = responder(&path);
                        if !delay.is_zero() {
                            std::thread::sleep(delay);
                        }

                        in_flight.fetch_sub(1, Ordering::SeqCst);

                        let reason = match status {
                            200 => "OK",
                            404 => "Not Found",
                            500 => "Internal Server Error",
                            _ => "Status",
                        };
                        let response = format!(
                            "HTTP/1.1 {status} {reason}\r\nContent-Type: application/xml; charset=utf-8\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                            body.len()
                        );
                        let _ = stream.write_all(response.as_bytes());
                        let _ = stream.flush();
                    }));
                }

                for worker in workers {
                    let _ = worker.join();
                }
            });

            Self {
                base_url: format!("http://{addr}"),
                max_in_flight,
                handle: Some(handle),
            }
        }

        fn url(&self, path: &str) -> String {
            format!("{}{path}", self.base_url)
        }

        fn max_in_flight(&self) -> usize {
            self.max_in_flight.load(Ordering::SeqCst)
        }

        fn join(mut self) {
            if let Some(handle) = self.handle.take() {
                handle.join().expect("mock server panicked");
            }
        }
    }

    impl Drop for MockHttpServer {
        fn drop(&mut self) {
            if let Some(handle) = self.handle.take() {
                let _ = handle.join();
            }
        }
    }

    #[test]
    #[test]
    fn sanitize_thumbnail_url_allows_youtube_cdns_and_rejects_untrusted() {
        for valid in [
            "https://i.ytimg.com/vi/abcDEF12345/hqdefault.jpg",
            "https://i1.ytimg.com/vi/abcDEF12345/hqdefault.jpg",
            "https://i9.ytimg.com/vi/abcDEF12345/hqdefault.jpg",
            "https://yt3.ggpht.com/ytc/avatar=s176",
            "https://yt3.googleusercontent.com/ytc/avatar=s176",
            "https://i.ytimg.com:443/vi/abcDEF12345/hqdefault.jpg",
        ] {
            assert_eq!(sanitize_thumbnail_url(valid), valid, "should allow {valid}");
        }
        assert_eq!(
            sanitize_thumbnail_url("//yt3.ggpht.com/large.jpg"),
            "https://yt3.ggpht.com/large.jpg"
        );

        for invalid in [
            "",
            "   ",
            "http://127.0.0.1:9999/marker.jpg",
            "http://i.ytimg.com/vi/abcDEF12345/hqdefault.jpg",
            "//untrusted.example/marker.jpg",
            "https://i.ytimg.com@untrusted.example/x.jpg",
            "https://@i.ytimg.com/x.jpg",
            "https://untrusted.example/i.ytimg.com/x.jpg",
            "https://evil-ytimg.com/x.jpg",
            "https://i.ytimg.com.evil.example/x.jpg",
            "https://.ytimg.com/x.jpg",
            "https://ytimg.com/x.jpg",
            "https://i.ytimg.com:8443/x.jpg",
            "https://i.ytimg.com\\@evil.example/x.jpg",
            "file:///etc/passwd",
            "https:///vi/abc/hqdefault.jpg",
        ] {
            assert_eq!(
                sanitize_thumbnail_url(invalid),
                "",
                "should reject {invalid}"
            );
        }
    }

    #[test]
    fn validate_youtube_feed_url_accepts_valid_urls() {
        let valid_urls = [
            feed_url_for_channel("UCuHHKbwC0TWjeqxbqdO-N_g".to_string(), false),
            feed_url_for_channel("UCuHHKbwC0TWjeqxbqdO-N_g".to_string(), true),
            feed_url_for_playlist("PL123_abc-XYZ".to_string()),
        ];
        for url in valid_urls {
            assert!(
                validate_youtube_feed_url(&url).is_ok(),
                "expected valid feed URL: {url}"
            );
        }
    }

    #[test]
    fn validate_youtube_feed_url_rejects_invalid_urls() {
        let invalid_urls = [
            // Cleartext HTTP
            "http://www.youtube.com/feeds/videos.xml?channel_id=UCuHHKbwC0TWjeqxbqdO-N_g",
            // Loopback / IP hosts
            "http://127.0.0.1:8080/feeds/videos.xml?channel_id=UCuHHKbwC0TWjeqxbqdO-N_g",
            "https://127.0.0.1/feeds/videos.xml?channel_id=UCuHHKbwC0TWjeqxbqdO-N_g",
            "https://[::1]/feeds/videos.xml?channel_id=UCuHHKbwC0TWjeqxbqdO-N_g",
            // Non-YouTube & trailing host tricks
            "https://evil.example/feeds/videos.xml?channel_id=UCuHHKbwC0TWjeqxbqdO-N_g",
            "https://www.youtube.com.evil.example/feeds/videos.xml?channel_id=UCuHHKbwC0TWjeqxbqdO-N_g",
            "https://youtube.com/feeds/videos.xml?channel_id=UCuHHKbwC0TWjeqxbqdO-N_g",
            "https://www.youtube.com./feeds/videos.xml?channel_id=UCuHHKbwC0TWjeqxbqdO-N_g",
            // Embedded credentials (userinfo)
            "https://user@www.youtube.com/feeds/videos.xml?channel_id=UCuHHKbwC0TWjeqxbqdO-N_g",
            "https://user:pass@www.youtube.com/feeds/videos.xml?channel_id=UCuHHKbwC0TWjeqxbqdO-N_g",
            "https://:pass@www.youtube.com/feeds/videos.xml?channel_id=UCuHHKbwC0TWjeqxbqdO-N_g",
            // Non-default port
            "https://www.youtube.com:8443/feeds/videos.xml?channel_id=UCuHHKbwC0TWjeqxbqdO-N_g",
            // Unexpected path
            "https://www.youtube.com/watch?channel_id=UCuHHKbwC0TWjeqxbqdO-N_g",
            "https://www.youtube.com/feeds/other.xml?channel_id=UCuHHKbwC0TWjeqxbqdO-N_g",
            "https://www.youtube.com/feeds/../feeds/other.xml?channel_id=UCuHHKbwC0TWjeqxbqdO-N_g",
            // Missing / invalid / extra query params & fragment
            "https://www.youtube.com/feeds/videos.xml",
            "https://www.youtube.com/feeds/videos.xml?channel_id=",
            "https://www.youtube.com/feeds/videos.xml?user=PanSci",
            "https://www.youtube.com/feeds/videos.xml?channel_id=UC123&extra=1",
            "https://www.youtube.com/feeds/videos.xml?channel_id=UC123&",
            "https://www.youtube.com/feeds/videos.xml?channel_id=UC%20123",
            "https://www.youtube.com/feeds/videos.xml?channel_id=UC123#frag",
        ];
        for url in invalid_urls {
            assert!(
                validate_youtube_feed_url(url).is_err(),
                "expected invalid feed URL to be rejected: {url}"
            );
        }
    }

    #[test]
    fn fetch_videos_rejects_loopback_direct_and_redirect_without_connecting() {
        use std::net::TcpListener;
        use std::sync::atomic::{AtomicUsize, Ordering};
        use std::sync::Arc;
        use std::thread;

        let listener = TcpListener::bind("127.0.0.1:0").expect("bind loopback");
        listener.set_nonblocking(true).expect("set nonblocking");
        let port = listener.local_addr().unwrap().port();
        let hits = Arc::new(AtomicUsize::new(0));
        let stop = Arc::new(std::sync::atomic::AtomicBool::new(false));

        let hits_bg = Arc::clone(&hits);
        let stop_bg = Arc::clone(&stop);
        let server = thread::spawn(move || {
            while !stop_bg.load(Ordering::SeqCst) {
                match listener.accept() {
                    Ok((_stream, _)) => {
                        hits_bg.fetch_add(1, Ordering::SeqCst);
                    }
                    Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                        thread::sleep(Duration::from_millis(5));
                    }
                    Err(_) => break,
                }
            }
        });

        let direct_url = format!("http://127.0.0.1:{port}/marker.xml");
        let direct_res = fetch_videos(vec![direct_url], String::new());
        let redirect_url = format!("http://127.0.0.1:{port}/redirect");
        let redirect_res = fetch_videos(vec![redirect_url], String::new());

        stop.store(true, Ordering::SeqCst);
        let _ = server.join();

        assert!(direct_res.is_err(), "direct loopback URL must be rejected");
        assert!(
            redirect_res.is_err(),
            "redirect loopback URL must be rejected"
        );
        assert_eq!(
            hits.load(Ordering::SeqCst),
            0,
            "loopback listener must receive 0 connections"
        );
    }

    #[test]
    fn fetch_feed_with_agent_rejects_3xx_redirect_without_following() {
        use std::io::{Read, Write};
        use std::net::TcpListener;
        use std::sync::atomic::{AtomicUsize, Ordering};
        use std::sync::Arc;
        use std::thread;

        let listener = TcpListener::bind("127.0.0.1:0").expect("bind loopback");
        let port = listener.local_addr().unwrap().port();
        let redirect_hits = Arc::new(AtomicUsize::new(0));
        let target_hits = Arc::new(AtomicUsize::new(0));

        let redirect_hits_bg = Arc::clone(&redirect_hits);
        let target_hits_bg = Arc::clone(&target_hits);
        let server = thread::spawn(move || {
            if let Ok((mut stream, _)) = listener.accept() {
                let mut buf = [0u8; 1024];
                let n = stream.read(&mut buf).unwrap_or(0);
                let req = String::from_utf8_lossy(&buf[..n]);
                if req.starts_with("GET /redirect ") {
                    redirect_hits_bg.fetch_add(1, Ordering::SeqCst);
                    let resp = format!(
                        "HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:{port}/redirected.xml\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                    );
                    let _ = stream.write_all(resp.as_bytes());
                } else {
                    target_hits_bg.fetch_add(1, Ordering::SeqCst);
                    let resp = "HTTP/1.1 200 OK\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
                    let _ = stream.write_all(resp.as_bytes());
                }
            }
        });

        let url = format!("http://127.0.0.1:{port}/redirect");
        let res = fetch_feed_with_agent(shared_agent(), &url);
        let _ = server.join();

        assert!(res.is_err(), "302 redirect response must be rejected");
        assert_eq!(redirect_hits.load(Ordering::SeqCst), 1);
        assert_eq!(
            target_hits.load(Ordering::SeqCst),
            0,
            "redirect target must not be requested"
        );
    }

    #[test]
    fn resolve_youtube_redirect_enforces_same_origin_https() {
        let base = url::Url::parse("https://www.youtube.com/@OldHandle").unwrap();

        let rel = resolve_youtube_redirect(&base, "/@NewHandle").expect("relative redirect");
        assert_eq!(rel.as_str(), "https://www.youtube.com/@NewHandle");

        let abs = resolve_youtube_redirect(&base, "https://www.youtube.com/@Canonical")
            .expect("absolute same-origin redirect");
        assert_eq!(abs.as_str(), "https://www.youtube.com/@Canonical");

        for bad_location in [
            "http://www.youtube.com/@NewHandle",
            "https://evil.example/@NewHandle",
            "//evil.example/@NewHandle",
            "https://www.youtube.com.evil.example/@NewHandle",
            "https://user@www.youtube.com/@NewHandle",
            "https://www.youtube.com:8443/@NewHandle",
            "http://127.0.0.1:8080/secret",
        ] {
            assert!(
                resolve_youtube_redirect(&base, bad_location).is_err(),
                "expected redirect target to be rejected: {bad_location}"
            );
        }
    }

    #[test]
    fn fetch_html_rejects_disallowed_redirect_without_following() {
        use std::io::{Read, Write};
        use std::net::TcpListener;
        use std::sync::atomic::{AtomicUsize, Ordering};
        use std::sync::Arc;
        use std::thread;

        assert!(
            fetch_html(shared_agent(), "http://127.0.0.1:1/test").is_err(),
            "fetch_html must reject non-YouTube/HTTP initial URLs"
        );

        let listener = TcpListener::bind("127.0.0.1:0").expect("bind loopback");
        let port = listener.local_addr().unwrap().port();
        let target_hits = Arc::new(AtomicUsize::new(0));
        let target_hits_bg = Arc::clone(&target_hits);

        let server = thread::spawn(move || {
            if let Ok((mut stream, _)) = listener.accept() {
                let mut buf = [0u8; 1024];
                let n = stream.read(&mut buf).unwrap_or(0);
                let req = String::from_utf8_lossy(&buf[..n]);
                if req.starts_with("GET /redirect ") {
                    let resp = format!(
                        "HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:{port}/secret\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                    );
                    let _ = stream.write_all(resp.as_bytes());
                } else {
                    target_hits_bg.fetch_add(1, Ordering::SeqCst);
                    let resp = "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok";
                    let _ = stream.write_all(resp.as_bytes());
                }
            }
        });

        let initial = url::Url::parse(&format!("http://127.0.0.1:{port}/redirect")).unwrap();
        let res = fetch_html_inner(shared_agent(), initial);
        let _ = server.join();

        assert!(
            res.is_err(),
            "fetch_html_inner must reject redirect to non-YouTube/HTTP target"
        );
        assert_eq!(
            target_hits.load(Ordering::SeqCst),
            0,
            "disallowed redirect target must not be requested"
        );
    }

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
            let connections = self.accepted_connections.load(Ordering::SeqCst);
            let headers = self.request_headers.lock().unwrap().clone();
            (connections, headers)
        }
    }
        }
    }

    #[test]
    fn parse_feed_sanitizes_thumbnail_urls() {
        let feed_xml = r#"<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns:yt="http://www.youtube.com/xml/schemas/2015" xmlns:media="http://search.yahoo.com/mrss/" xmlns="http://www.w3.org/2005/Atom">
  <entry>
    <yt:videoId>vid1</yt:videoId>
    <yt:channelId>UCuHHKbwC0TWjeqxbqdO-N_g</yt:channelId>
    <title>Malicious Empty Tag</title>
    <published>2026-12-18T10:00:00+00:00</published>
    <media:group>
      <media:thumbnail url="http://127.0.0.1:9999/marker.jpg"/>
    </media:group>
  </entry>
  <entry>
    <yt:videoId>vid2</yt:videoId>
    <yt:channelId>UCuHHKbwC0TWjeqxbqdO-N_g</yt:channelId>
    <title>Malicious Start Tag</title>
    <published>2026-12-18T09:00:00+00:00</published>
    <media:group>
      <media:thumbnail url="https://i.ytimg.com@untrusted.example/x.jpg"></media:thumbnail>
    </media:group>
  </entry>
  <entry>
    <yt:videoId>vid3</yt:videoId>
    <yt:channelId>UCuHHKbwC0TWjeqxbqdO-N_g</yt:channelId>
    <title>Valid Thumbnail</title>
    <published>2026-12-18T08:00:00+00:00</published>
    <media:group>
      <media:thumbnail url="https://i2.ytimg.com/vi/vid3/hqdefault.jpg"/>
    </media:group>
  </entry>
</feed>"#;
        let videos = parse_feed(feed_xml.to_string()).unwrap();
        assert_eq!(videos.len(), 3);
        assert!(videos[0].thumbnail_url.is_empty());
        assert!(videos[1].thumbnail_url.is_empty());
        assert_eq!(
            videos[2].thumbnail_url,
            "https://i2.ytimg.com/vi/vid3/hqdefault.jpg"
        );
    }

    #[test]
    fn parse_search_results_sanitizes_thumbnail_urls() {
        let search_html = r#"<html><head><script>var ytInitialData = {"contents":{"sectionListRenderer":{"contents":[{"itemSectionRenderer":{"contents":[
          {"channelRenderer":{"channelId":"UCaaaaaaaaaaaaaaaaaaaaaa","title":{"simpleText":"Loopback"},"thumbnail":{"thumbnails":[{"url":"http://127.0.0.1:9999/marker.jpg"}]}}},
          {"channelRenderer":{"channelId":"UCbbbbbbbbbbbbbbbbbbbbbb","title":{"simpleText":"ProtocolRelativeUntrusted"},"thumbnail":{"thumbnails":[{"url":"//untrusted.example/marker.jpg"}]}}},
          {"channelRenderer":{"channelId":"UCcccccccccccccccccccccc","title":{"simpleText":"UserinfoSmuggling"},"thumbnail":{"thumbnails":[{"url":"https://i.ytimg.com@untrusted.example/x.jpg"}]}}},
          {"channelRenderer":{"channelId":"UCdddddddddddddddddddddd","title":{"simpleText":"Valid"},"thumbnail":{"thumbnails":[{"url":"//yt3.googleusercontent.com/real.jpg"}]}}}
        ]}}]}}};</script></head></html>"#;
        let candidates = parse_search_results(search_html);
        assert_eq!(candidates.len(), 4);
        assert!(candidates[0].thumbnail_url.is_empty());
        assert!(candidates[1].thumbnail_url.is_empty());
        assert!(candidates[2].thumbnail_url.is_empty());
        assert_eq!(
            candidates[3].thumbnail_url,
            "https://yt3.googleusercontent.com/real.jpg"
        );
    }

    #[test]
    fn extract_meta_content_stays_within_single_meta_tag() {
        let html = r#"<meta content="https://yt3.ggpht.com/real.jpg" property="og:image"><div data-x='content="http://127.0.0.1:9999/marker.jpg"'></div>"#;
        assert_eq!(
            extract_meta_content(html, "og:image").as_deref(),
            Some("https://yt3.ggpht.com/real.jpg")
        );

        // Missing content on matching <meta> must not cross tag boundary into <div>.
        let missing_content = r#"<meta property="og:image"><div data-x='content="http://127.0.0.1:9999/marker.jpg"'></div>"#;
        assert_eq!(extract_meta_content(missing_content, "og:image"), None);

        // Standard property-before-content order with multiple meta tags.
        let multi = r#"<meta property="og:title" content="PanSci &amp; Co"><meta property="og:image" content="https://yt3.ggpht.com/avatar.jpg" />"#;
        assert_eq!(
            extract_meta_content(multi, "og:title").as_deref(),
            Some("PanSci & Co")
        );
        assert_eq!(
            extract_meta_content(multi, "og:image").as_deref(),
            Some("https://yt3.ggpht.com/avatar.jpg")
        );
    }

    #[test]
    fn parse_handle_page_candidate_sanitizes_og_image() {
        let untrusted_html = r#"<html><head>
            <meta property="og:title" content="Evil">
            <meta property="og:image" content="http://127.0.0.1:9999/marker.jpg">
            <script>{"channelId":"UCuHHKbwC0TWjeqxbqdO-N_g"}</script>
        </head></html>"#;
        let candidate = parse_handle_page_candidate(untrusted_html, "evil").unwrap();
        assert!(candidate.thumbnail_url.is_empty());

        let trusted_html = r#"<html><head>
            <meta content="https://yt3.ggpht.com/real.jpg" property="og:image">
            <div data-x='content="http://127.0.0.1:9999/marker.jpg"'></div>
            <script>{"channelId":"UCuHHKbwC0TWjeqxbqdO-N_g"}</script>
        </head></html>"#;
        let candidate = parse_handle_page_candidate(trusted_html, "real").unwrap();
        assert_eq!(candidate.thumbnail_url, "https://yt3.ggpht.com/real.jpg");
    }

    #[test]
    fn fetch_videos_single_url_fast_path() {
        let server = MockHttpServer::start(1, |_path| {
            (
                200,
                feed_xml("single_1", "Single Video", "2026-12-20T10:00:00+00:00"),
                Duration::ZERO,
            )
        });

        let urls = vec![server.url("/feed/0")];
        let videos = fetch_videos_impl(urls, String::new(), false).expect("single feed ok");
        assert_eq!(videos.len(), 1);
        assert_eq!(videos[0].video_id, "single_1");
        server.join();
    }

    #[test]
    fn fetch_videos_runs_in_parallel() {
        let feed_count = 6usize;
        let per_feed_delay = Duration::from_millis(120);
        let server = MockHttpServer::start(feed_count, move |path| {
            let idx: usize = path
                .rsplit('/')
                .next()
                .and_then(|s| s.parse().ok())
                .unwrap_or(0);
            let xml = feed_xml(
                &format!("vid_{idx}"),
                &format!("Title {idx}"),
                &format!("2026-12-20T10:00:{idx:02}+00:00"),
            );
            (200, xml, per_feed_delay)
        });

        let urls: Vec<String> = (0..feed_count)
            .map(|i| server.url(&format!("/feed/{i}")))
            .collect();

        let started = std::time::Instant::now();
        let videos = fetch_videos_impl(urls, String::new(), false).expect("parallel fetch ok");
        let elapsed = started.elapsed();

        assert_eq!(videos.len(), feed_count);
        // Sorted by published descending: vid_5 is newest.
        assert_eq!(videos[0].video_id, "vid_5");
        assert_eq!(videos[feed_count - 1].video_id, "vid_0");
        assert!(
            server.max_in_flight() >= 2,
            "expected concurrent requests, got max_in_flight={}",
            server.max_in_flight()
        );
        // Sequential would take at least 6 * 120ms = 720ms.
        assert!(
            elapsed < Duration::from_millis(500),
            "expected parallel speedup (<500ms), elapsed={elapsed:?}"
        );
        server.join();
    }

    #[test]
    fn fetch_videos_tolerates_partial_failures() {
        let server = MockHttpServer::start(4, |path| match path {
            "/ok-1" => (
                200,
                feed_xml("ok_1", "Alpha Video", "2026-12-20T10:00:01+00:00"),
                Duration::from_millis(20),
            ),
            "/http-500" => (500, "internal error".to_string(), Duration::ZERO),
            "/bad-xml" => (200, "<feed><entry></feed>".to_string(), Duration::ZERO),
            "/ok-2" => (
                200,
                feed_xml("ok_2", "Beta Video", "2026-12-20T10:00:02+00:00"),
                Duration::from_millis(20),
            ),
            _ => (404, "not found".to_string(), Duration::ZERO),
        });

        let urls = vec![
            server.url("/ok-1"),
            server.url("/http-500"),
            server.url("/bad-xml"),
            server.url("/ok-2"),
        ];
        let videos = fetch_videos_impl(urls, String::new(), false).expect("partial failure should succeed");
        let ids: Vec<&str> = videos.iter().map(|v| v.video_id.as_str()).collect();
        assert_eq!(ids, vec!["ok_2", "ok_1"]);
        server.join();
    }

    #[test]
    fn fetch_videos_preserves_error_order_when_all_fail() {
        let server = MockHttpServer::start(3, |path| match path {
            // Make earlier URLs finish later to ensure ordering is by input index, not completion time.
            "/fail-0" => (500, "err0".to_string(), Duration::from_millis(120)),
            "/fail-1" => (
                200,
                "<feed><entry></feed>".to_string(),
                Duration::from_millis(60),
            ),
            "/fail-2" => (404, "err2".to_string(), Duration::ZERO),
            _ => (404, "unexpected".to_string(), Duration::ZERO),
        });

        let urls = vec![
            server.url("/fail-0"),
            server.url("/fail-1"),
            server.url("/fail-2"),
        ];
        let err = fetch_videos_impl(urls.clone(), String::new(), false).expect_err("all failures should error");
        assert!(
            err.starts_with("所有 feed 都抓取失敗：\n"),
            "unexpected error prefix: {err}"
        );

        let lines: Vec<&str> = err.lines().skip(1).collect();
        assert_eq!(lines.len(), 3, "expected 3 error lines: {err}");
        assert!(lines[0].starts_with(&format!("{}: ", urls[0])), "line 0: {}", lines[0]);
        assert!(lines[1].starts_with(&format!("{}: ", urls[1])), "line 1: {}", lines[1]);
        assert!(lines[2].starts_with(&format!("{}: ", urls[2])), "line 2: {}", lines[2]);
        server.join();
    }

    #[test]
    fn fetch_videos_caps_concurrency_above_limit() {
        let feed_count = MAX_CONCURRENT_FEED_FETCHES + 4;
        let server = MockHttpServer::start(feed_count, |path| {
            let idx: usize = path
                .rsplit('/')
                .next()
                .and_then(|s| s.parse().ok())
                .unwrap_or(0);
            let xml = feed_xml(
                &format!("cap_{idx}"),
                &format!("Capped {idx}"),
                &format!("2026-12-20T10:00:{idx:02}+00:00"),
            );
            (200, xml, Duration::from_millis(80))
        });

        let urls: Vec<String> = (0..feed_count)
            .map(|i| server.url(&format!("/feed/{i}")))
            .collect();

        let videos = fetch_videos_impl(urls, String::new(), false).expect("bounded concurrency fetch ok");
        assert_eq!(videos.len(), feed_count);
        let peak = server.max_in_flight();
        assert!(
            (2..=MAX_CONCURRENT_FEED_FETCHES).contains(&peak),
            "expected 2 <= max_in_flight <= {MAX_CONCURRENT_FEED_FETCHES}, got {peak}"
        );
        server.join();
    }

    #[test]
    fn fetch_videos_reuses_keep_alive_connection_across_calls() {
        let server = KeepAliveTestServer::start(SAMPLE, "application/atom+xml", 2);

        // Call the post-validation transport helper directly because `fetch_videos`
        // enforces the strict https://www.youtube.com allowlist and rejects loopback URLs.
        let first = fetch_feed_with_agent(shared_agent(), &server.url).expect("first fetch");
        let second = fetch_feed_with_agent(shared_agent(), &server.url).expect("second fetch");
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
        let url = url::Url::parse(&server.url).expect("parse loopback url");

        // Call the post-validation transport helper directly because `fetch_html`
        // enforces the strict https://www.youtube.com allowlist and rejects loopback URLs.
        let first = fetch_html_inner(shared_agent(), url.clone()).expect("first html fetch");
        let second = fetch_html_inner(shared_agent(), url).expect("second html fetch");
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
