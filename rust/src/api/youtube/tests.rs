use super::*;

const SAMPLE: &str = include_str!("../../../tests/fixtures/sample_feed.xml");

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
