use rust_core::innertube::{
    is_date_or_views_or_type, is_disallowed_content_title, normalize_artist_name,
    normalize_track_title, parse_duration_string, query_allows_variants,
    strip_variant_annotations, InnerTubeClient,
};

#[test]
fn test_duration_parsing_units() {
    // Required PATCH_BUGS values: "3:25", "0:45", "1:02:10", missing and live values
    assert_eq!(parse_duration_string("3:25"), Some(205_000));
    assert_eq!(parse_duration_string("0:45"), Some(45_000));
    assert_eq!(parse_duration_string("1:02:10"), Some(3_730_000));
    assert_eq!(parse_duration_string("3:32"), Some(212_000));
    assert_eq!(parse_duration_string("12:00"), Some(720_000));
    assert_eq!(parse_duration_string("Song • 3:25"), Some(205_000));
    assert_eq!(parse_duration_string("• 0:45"), Some(45_000));

    // Missing, empty, or live stream values must yield None
    assert_eq!(parse_duration_string(""), None);
    assert_eq!(parse_duration_string("   "), None);
    assert_eq!(parse_duration_string("LIVE"), None);
    assert_eq!(parse_duration_string("Live"), None);
    assert_eq!(parse_duration_string("live"), None);
    assert_eq!(parse_duration_string("3 years ago"), None);
    assert_eq!(parse_duration_string("1.2M views"), None);
    assert_eq!(parse_duration_string("Song"), None);
}

#[test]
fn test_date_and_views_detection() {
    assert!(is_date_or_views_or_type("Song"));
    assert!(is_date_or_views_or_type("Video"));
    assert!(is_date_or_views_or_type("Single"));
    assert!(is_date_or_views_or_type("EP"));
    assert!(is_date_or_views_or_type("Album"));
    assert!(is_date_or_views_or_type("1.2M views"));
    assert!(is_date_or_views_or_type("500K plays"));
    assert!(is_date_or_views_or_type("3 years ago"));
    assert!(is_date_or_views_or_type("1 month ago"));
    assert!(is_date_or_views_or_type("yesterday"));
    assert!(is_date_or_views_or_type("2024"));
    assert!(is_date_or_views_or_type("1987"));

    // Real artists must NOT be classified as date or views
    assert!(!is_date_or_views_or_type("Rick Astley"));
    assert!(!is_date_or_views_or_type("Daft Punk"));
    assert!(!is_date_or_views_or_type("The Weeknd"));
    assert!(!is_date_or_views_or_type("Taylor Swift"));
    assert!(!is_date_or_views_or_type("Adele"));
}

#[test]
fn test_title_normalization_and_variant_deduplication() {
    let t1 = "Never Gonna Give You Up (Official Music Video)";
    let t2 = "Never Gonna Give You Up (Live at Wembley)";
    let t3 = "Never Gonna Give You Up (Sped Up)";
    let t4 = "Never Gonna Give You Up - Lyric Video";
    let t5 = "Never Gonna Give You Up";

    assert_eq!(strip_variant_annotations(t1), "Never Gonna Give You Up");
    assert_eq!(strip_variant_annotations(t2), "Never Gonna Give You Up");
    assert_eq!(strip_variant_annotations(t3), "Never Gonna Give You Up");
    assert_eq!(strip_variant_annotations(t4), "Never Gonna Give You Up");

    let n1 = normalize_track_title(t1);
    let n2 = normalize_track_title(t2);
    let n3 = normalize_track_title(t3);
    let n4 = normalize_track_title(t4);
    let n5 = normalize_track_title(t5);

    assert_eq!(n1, "never gonna give you up");
    assert_eq!(n2, "never gonna give you up");
    assert_eq!(n3, "never gonna give you up");
    assert_eq!(n4, "never gonna give you up");
    assert_eq!(n5, "never gonna give you up");

    // Featured artists in parentheses should be preserved
    let feat = "Get Lucky (feat. Pharrell Williams)";
    assert_eq!(normalize_track_title(feat), "get lucky feat pharrell williams");
}

#[test]
fn test_query_variant_detection() {
    assert!(!query_allows_variants("Never Gonna Give You Up"));
    assert!(!query_allows_variants("Daft Punk Get Lucky"));
    assert!(query_allows_variants("Never Gonna Give You Up live"));
    assert!(query_allows_variants("Daft Punk remix"));
    assert!(query_allows_variants("Blinding Lights sped up"));
    assert!(query_allows_variants("Hotel California acoustic"));
}

#[test]
fn test_disallowed_content_titles() {
    assert!(is_disallowed_content_title("8 hour deep sleep rain sounds"));
    assert!(is_disallowed_content_title("10 Hours of White Noise"));
    assert!(is_disallowed_content_title("Full Album HQ Audio"));
    assert!(is_disallowed_content_title("Joe Rogan Podcast #1234"));
    assert!(is_disallowed_content_title("Study Music Mix - Relaxing Lo-Fi"));
    assert!(!is_disallowed_content_title("Get Lucky"));
    assert!(!is_disallowed_content_title("Blinding Lights"));
}

#[test]
fn test_live_search_quality_and_deduplication() {
    let client = InnerTubeClient::new();
    let query = "Never Gonna Give You Up";
    let tracks = client.search(query).expect("Search must succeed");

    assert!(!tracks.is_empty(), "Should return search tracks");

    let mut seen_canonical = std::collections::HashSet::new();

    for track in &tracks {
        // 1. Require artist, never empty or date/view
        assert!(!track.artist.trim().is_empty(), "Artist must not be empty");
        assert!(
            !is_date_or_views_or_type(&track.artist),
            "Artist '{}' must not be a date or view count",
            track.artist
        );

        // 2. Duration filter: 60s to 12 min (allow 50s to 720s)
        if track.duration_ms > 0 {
            assert!(
                track.duration_ms >= 50_000 && track.duration_ms <= 720_000,
                "Duration {}ms for '{}' is out of 60s-12min range",
                track.duration_ms,
                track.title
            );
        }

        // 3. No 8-hour, podcast or full album
        assert!(
            !is_disallowed_content_title(&track.title),
            "Disallowed content found: '{}'",
            track.title
        );

        // 4. No duplicate canonical versions
        let canonical_key = format!("{}:{}", normalize_track_title(&track.title), normalize_artist_name(&track.artist));
        assert!(
            seen_canonical.insert(canonical_key.clone()),
            "Duplicate canonical version found in results: '{}' (key: '{}')",
            track.title,
            canonical_key
        );
    }

    println!("Verified {} clean de-duplicated song results for '{}'", tracks.len(), query);
}
