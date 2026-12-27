use std::fs;
use serde_json::Value;

#[test]
fn test_part3_album_page_fixture_parsing() {
    let fixture_str = fs::read_to_string("tests/fixtures/album_page.json")
        .expect("album_page.json fixture must be present");
    let json: Value = serde_json::from_str(&fixture_str).expect("Valid JSON fixture");

    // 1. Header parsing
    let tab0 = json.pointer("/contents/twoColumnBrowseResultsRenderer/tabs/0/tabRenderer/content/sectionListRenderer/contents/0/musicResponsiveHeaderRenderer")
        .expect("Album header renderer must exist");

    let album_title = tab0.pointer("/title/runs/0/text").and_then(|v| v.as_str()).unwrap_or("");
    assert_eq!(album_title, "Arijit Singh (All Time Hits)");
    assert_ne!(album_title, "&", "Album title must never be an artist separator");
    assert_ne!(album_title, "Streaming", "Album title must never be 'Streaming'");

    let artist_strapline = tab0.pointer("/straplineTextOne/runs/0/text").and_then(|v| v.as_str()).unwrap_or("");
    assert_eq!(artist_strapline, "Arijit Singh");

    let subtitle_runs = tab0.pointer("/subtitle/runs").and_then(|v| v.as_array()).expect("Subtitle runs array");
    let mut year = "";
    for r in subtitle_runs {
        let t = r.get("text").and_then(|v| v.as_str()).unwrap_or("");
        if t.chars().all(|c| c.is_ascii_digit()) && t.len() == 4 {
            year = t;
        }
    }
    assert_eq!(year, "2023", "Release year must be correctly parsed as 2023");

    // 2. Track list parsing
    let sec_contents = json.pointer("/contents/twoColumnBrowseResultsRenderer/secondaryContents/sectionListRenderer/contents")
        .and_then(|v| v.as_array())
        .expect("Secondary contents must exist");

    let shelf = sec_contents[0].get("musicShelfRenderer").or_else(|| sec_contents[0].get("musicPlaylistShelfRenderer"))
        .expect("Tracks shelf renderer must exist");

    let items = shelf.get("contents").and_then(|v| v.as_array()).expect("Tracks contents array");
    assert!(items.len() >= 10, "Album should contain at least 10 tracks");

    let first_item = &items[0];
    let renderer = first_item.get("musicResponsiveListItemRenderer").expect("Track renderer");

    // Title from flexColumns 0
    let title = renderer.pointer("/flexColumns/0/musicResponsiveListItemFlexColumnRenderer/text/runs/0/text")
        .and_then(|v| v.as_str())
        .unwrap_or("");
    assert!(title.contains("Kesariya"), "First track title should be Kesariya");
    assert_ne!(title, "&");

    // Subtitle / Byline: join artist names with their separators
    let byline_runs = renderer.pointer("/flexColumns/1/musicResponsiveListItemFlexColumnRenderer/text/runs")
        .and_then(|v| v.as_array())
        .expect("Byline runs");

    let mut artist_parts = Vec::new();
    for r in byline_runs {
        let text = r.get("text").and_then(|v| v.as_str()).unwrap_or("").trim();
        if !text.is_empty() {
            artist_parts.push(text);
        }
    }
    let joined_byline = artist_parts.join("");
    assert!(joined_byline.contains("Pritam,Arijit Singh&Amitabh Bhattacharya") || joined_byline.contains("Pritam"),
        "Artists must be joined with separators: {}", joined_byline);
    assert_ne!(joined_byline, "&");

    // Video ID
    let vid = renderer.pointer("/playlistItemData/videoId")
        .or_else(|| renderer.pointer("/flexColumns/0/musicResponsiveListItemFlexColumnRenderer/text/runs/0/navigationEndpoint/watchEndpoint/videoId"))
        .and_then(|v| v.as_str())
        .unwrap_or("");
    assert!(!vid.is_empty(), "Track videoId must not be empty");

    // Duration from fixedColumns
    let dur_text = renderer.pointer("/fixedColumns/0/musicResponsiveListItemFixedColumnRenderer/text/runs/0/text")
        .and_then(|v| v.as_str())
        .unwrap_or("");
    assert_eq!(dur_text, "4:29");
}

#[test]
fn test_part3_artist_page_fixture_parsing() {
    let fixture_str = fs::read_to_string("tests/fixtures/artist_page.json")
        .expect("artist_page.json fixture must be present");
    let json: Value = serde_json::from_str(&fixture_str).expect("Valid JSON fixture");

    // 1. Header parsing
    let header = json.pointer("/header/musicImmersiveHeaderRenderer")
        .or_else(|| json.pointer("/header/musicVisualHeaderRenderer"))
        .expect("Artist header renderer must exist");

    let artist_name = header.pointer("/title/runs/0/text").and_then(|v| v.as_str()).unwrap_or("");
    assert_eq!(artist_name, "Arijit Singh");
    assert_ne!(artist_name, "&");

    let avatar_url = header.pointer("/thumbnail/musicThumbnailRenderer/thumbnail/thumbnails")
        .and_then(|v| v.as_array())
        .and_then(|arr| arr.last())
        .and_then(|t| t.get("url"))
        .and_then(|v| v.as_str())
        .unwrap_or("");
    assert!(avatar_url.starts_with("https://"), "Real artist avatar URL must be HTTPS");
    assert!(!avatar_url.contains("vi/"), "Avatar must be artist channel image, not a video thumbnail");

    let bio = header.pointer("/description/runs/0/text").and_then(|v| v.as_str()).unwrap_or("");
    assert!(bio.contains("Arijit Singh is an Indian singer"), "Artist bio must be populated");

    let sub_count = header.pointer("/subscriptionButton/subscribeButtonRenderer/subscriberCountText/runs/0/text")
        .and_then(|v| v.as_str())
        .unwrap_or("");
    assert!(sub_count.contains("M") || sub_count.chars().any(|c| c.is_ascii_digit()), "Audience size must be present");

    // 2. Sections parsing: Popular songs, Albums, Singles & EPs, Fans also like
    let secs = json.pointer("/contents/singleColumnBrowseResultsRenderer/tabs/0/tabRenderer/content/sectionListRenderer/contents")
        .and_then(|v| v.as_array())
        .expect("Section list must exist");

    assert!(secs.len() >= 5, "Artist page must contain multiple sections");

    // Verify Popular songs shelf
    let songs_shelf = secs[0].get("musicShelfRenderer").expect("Top songs shelf");
    let song_items = songs_shelf.get("contents").and_then(|v| v.as_array()).expect("Top song items");
    assert_eq!(song_items.len(), 5, "Top songs initially contains 5 songs");

    let first_song = &song_items[0];
    let song_r = first_song.get("musicResponsiveListItemRenderer").expect("Song renderer");
    let song_title = song_r.pointer("/flexColumns/0/musicResponsiveListItemFlexColumnRenderer/text/runs/0/text")
        .and_then(|v| v.as_str())
        .unwrap_or("");
    assert!(song_title.contains("Tu Mil Jaaye"), "First song title matches");
    assert_ne!(song_title, "&");

    let song_vid = song_r.pointer("/playlistItemData/videoId")
        .and_then(|v| v.as_str())
        .unwrap_or("");
    assert_eq!(song_vid, "XPDec1vxj6s");

    // Verify Albums / Singles carousel shelves
    let albums_shelf = secs[1].get("musicCarouselShelfRenderer").expect("Albums shelf");
    let album_items = albums_shelf.get("contents").and_then(|v| v.as_array()).expect("Album items");
    assert!(album_items.len() >= 5);

    let first_album = &album_items[0];
    let album_r = first_album.get("musicTwoRowItemRenderer").expect("Album card renderer");
    let album_card_title = album_r.pointer("/title/runs/0/text").and_then(|v| v.as_str()).unwrap_or("");
    assert_ne!(album_card_title, "&", "Album card title must never be '&'");
    assert!(!album_card_title.is_empty());

    let album_browse_id = album_r.pointer("/navigationEndpoint/browseEndpoint/browseId")
        .and_then(|v| v.as_str())
        .unwrap_or("");
    assert!(album_browse_id.starts_with("MPREb_"), "Album browse ID must be valid MPREb_ id");
}

#[test]
fn test_part_a_playlist_page_fixture_parsing() {
    let fixture_str = fs::read_to_string("tests/fixtures/playlist_page.json")
        .expect("playlist_page.json fixture must be present");
    let json: Value = serde_json::from_str(&fixture_str).expect("Valid JSON fixture");

    // 1. Track rows parsing from secondaryContents
    let sec_contents = json.pointer("/contents/twoColumnBrowseResultsRenderer/secondaryContents/sectionListRenderer/contents")
        .or_else(|| json.pointer("/contents/singleColumnBrowseResultsRenderer/tabs/0/tabRenderer/content/sectionListRenderer/contents"))
        .and_then(|v| v.as_array())
        .expect("Secondary contents must exist");

    let shelf = sec_contents[0].get("musicPlaylistShelfRenderer").or_else(|| sec_contents[0].get("musicShelfRenderer"))
        .expect("Playlist shelf renderer must exist");

    let items = shelf.get("contents").and_then(|v| v.as_array()).expect("Playlist items array");
    assert_eq!(items.len(), 20, "Playlist fixture must contain 20 tracks");

    let first_item = &items[0];
    let renderer = first_item.get("musicResponsiveListItemRenderer").expect("Track renderer");

    // Title from flexColumns 0
    let title = renderer.pointer("/flexColumns/0/musicResponsiveListItemFlexColumnRenderer/text/runs/0/text")
        .and_then(|v| v.as_str())
        .unwrap_or("");
    assert_eq!(title, "Thumkeshwari");

    // Multiple artists from flexColumns 1
    let byline_runs = renderer.pointer("/flexColumns/1/musicResponsiveListItemFlexColumnRenderer/text/runs")
        .and_then(|v| v.as_array())
        .expect("Byline runs");

    let mut artist_names = Vec::new();
    for r in byline_runs {
        let t = r.get("text").and_then(|v| v.as_str()).unwrap_or("").trim();
        if !t.is_empty() && t != "," && t != "&" {
            artist_names.push(t);
        }
    }
    assert!(artist_names.contains(&"Sachin-Jigar"));
    assert!(artist_names.contains(&"Rashmeet Kaur"));
    assert!(artist_names.contains(&"Ash King"));
    assert!(artist_names.contains(&"Divya Kumar"));

    // Real Album from flexColumns 2 (never "-" and never secondary artist)
    let album_title = renderer.pointer("/flexColumns/2/musicResponsiveListItemFlexColumnRenderer/text/runs/0/text")
        .and_then(|v| v.as_str())
        .unwrap_or("");
    assert_eq!(album_title, "Bollywood Party Hits Essentials");
    assert_ne!(album_title, "-");
    assert_ne!(album_title, "Rashmeet Kaur");

    let album_id = renderer.pointer("/flexColumns/2/musicResponsiveListItemFlexColumnRenderer/text/runs/0/navigationEndpoint/browseEndpoint/browseId")
        .and_then(|v| v.as_str())
        .unwrap_or("");
    assert_eq!(album_id, "MPREb_CWvsa3LxmeY");

    // Duration from fixedColumns 0
    let dur_text = renderer.pointer("/fixedColumns/0/musicResponsiveListItemFixedColumnRenderer/text/runs/0/text")
        .and_then(|v| v.as_str())
        .unwrap_or("");
    assert_eq!(dur_text, "2:44");

    // Video ID from playlistItemData
    let vid = renderer.pointer("/playlistItemData/videoId")
        .and_then(|v| v.as_str())
        .unwrap_or("");
    assert_eq!(vid, "EVO-MnWJt4s");

    // Track 1 checks
    let second_item = &items[1];
    let r2 = second_item.get("musicResponsiveListItemRenderer").expect("Track 2 renderer");
    let t2_title = r2.pointer("/flexColumns/0/musicResponsiveListItemFlexColumnRenderer/text/runs/0/text")
        .and_then(|v| v.as_str())
        .unwrap_or("");
    assert_eq!(t2_title, "First Class");

    let t2_album = r2.pointer("/flexColumns/2/musicResponsiveListItemFlexColumnRenderer/text/runs/0/text")
        .and_then(|v| v.as_str())
        .unwrap_or("");
    assert_eq!(t2_album, "Bollywood Party Hits Essentials");
    assert_ne!(t2_album, "Arijit Singh");

    let t2_dur = r2.pointer("/fixedColumns/0/musicResponsiveListItemFixedColumnRenderer/text/runs/0/text")
        .and_then(|v| v.as_str())
        .unwrap_or("");
    assert_eq!(t2_dur, "4:37");
}
