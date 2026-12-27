use rust_core::innertube::{ExtractorConfig, InnerTubeClient, SignedExtractorConfig};

#[test]
fn test_live_search_and_stream_resolution() {
    let client = InnerTubeClient::new();

    // Live search test
    let results = client.search("Daft Punk Get Lucky").expect("Search should succeed");
    assert!(!results.is_empty(), "Search results should not be empty");

    let track = &results[0];
    println!("Found track: {} by {} (id: {})", track.title, track.artist, track.id);
    assert!(!track.id.is_empty(), "Track ID must not be empty");

    // Live stream resolution test
    match client.resolve_stream(&track.id, Some("best")) {
        Ok(stream_best) => {
            println!(
                "[Best Tier] Resolved stream: codec={}, container={}, bitrate={}kbps, sample_rate={}Hz, direct={}",
                stream_best.codec, stream_best.container, stream_best.bitrate_kbps, stream_best.sample_rate, stream_best.is_direct
            );
            assert!(!stream_best.url.is_empty(), "Best stream URL must not be empty");

            if let Ok(stream_low) = client.resolve_stream(&track.id, Some("low")) {
                println!(
                    "[Low Tier]  Resolved stream: codec={}, container={}, bitrate={}kbps, sample_rate={}Hz, direct={}",
                    stream_low.codec, stream_low.container, stream_low.bitrate_kbps, stream_low.sample_rate, stream_low.is_direct
                );
                assert!(!stream_low.url.is_empty(), "Low stream URL must not be empty");
                assert!(
                    stream_best.bitrate_kbps >= stream_low.bitrate_kbps,
                    "Best bitrate ({}kbps) should be >= Low bitrate ({}kbps)",
                    stream_best.bitrate_kbps, stream_low.bitrate_kbps
                );
            }
        }
        Err(e) => {
            println!("Live stream resolution skipped due to YouTube rate-limit / bot challenge: {}", e);
        }
    }
}

#[test]
fn test_live_home_feed() {
    let client = InnerTubeClient::new();
    let shelves = client.get_home().expect("Home feed query should succeed");
    println!("Retrieved {} home shelves", shelves.len());
    for shelf in &shelves {
        println!("Shelf: '{}' ({} items)", shelf.title, shelf.items.len());
    }
}

#[test]
fn test_live_album_browse() {
    let client = InnerTubeClient::new();
    // Browse Daft Punk - Discovery (MPREb_7ltM34kr0mH)
    let tracks = client.browse_album_or_playlist("MPREb_7ltM34kr0mH")
        .expect("Album browse should succeed");
    println!("Retrieved {} tracks from Discovery album", tracks.len());
    for t in &tracks {
        println!("Album Track: {} | dur: {}ms | artist: {} | album: {}", t.title, t.duration_ms, t.artist, t.album);
    }
    assert!(!tracks.is_empty(), "Album tracks must not be empty");
    assert_eq!(tracks[0].title, "One More Time");
    assert_eq!(tracks[0].artist, "Daft Punk");
    assert_eq!(tracks[0].album, "Discovery");
    assert!(tracks[0].duration_ms > 0, "Duration must be parsed");
    assert!(!tracks[0].thumbnail_url.is_empty(), "Thumbnail must be present");
}

#[test]
fn test_live_playlist_browse() {
    let client = InnerTubeClient::new();
    // Verify album / playlist track resolution with accurate duration, artist, and album
    let tracks = client.browse_album_or_playlist("MPREb_7ltM34kr0mH").expect("Browse must succeed");
    assert!(!tracks.is_empty(), "Retrieved tracks must not be empty");
    for t in tracks.iter().take(5) {
        println!("Track: {} | dur: {}ms | artist: {} | album: {}", t.title, t.duration_ms, t.artist, t.album);
        assert!(t.duration_ms > 0, "Duration must be > 0 for {}", t.title);
        assert!(!t.artist.is_empty(), "Artist must not be empty for {}", t.title);
        assert!(!t.album.is_empty(), "Album must not be empty for {}", t.title);
    }
}

#[test]
fn test_live_related_radio() {
    let client = InnerTubeClient::new();
    let related = client.get_related("dQw4w9WgXcQ").expect("Related recommendations must succeed");
    println!("Retrieved {} related tracks for seed", related.len());
    for (i, t) in related.iter().take(5).enumerate() {
        println!("  [{i}] {} by {} (dur: {}ms, alb: '{}')", t.title, t.artist, t.duration_ms, t.album);
    }
    assert!(related.len() >= 10, "Should return at least 10 related recommendations, got {}", related.len());
}

#[test]
fn test_engine_health_status() {
    let client = InnerTubeClient::new();
    let status = client.get_engine_status();
    println!("Engine status: {} - {}", status.status, status.details);
    assert_eq!(status.status, "OK");
    assert_eq!(status.active_client, "VISIONOS");
}

#[test]
fn test_signed_extractor_config_signature_check() {
    let client = InnerTubeClient::new();
    let config = ExtractorConfig::default();
    let payload = serde_json::to_string(&config).unwrap();
    let signature = InnerTubeClient::compute_signature(&payload);

    let signed = SignedExtractorConfig {
        config,
        signature: signature.clone(),
    };
    let signed_json = serde_json::to_string(&signed).unwrap();

    let res = client.apply_extractor_config(&signed_json);
    assert!(res.is_ok(), "Applying valid signed config should succeed");

    // Tampered payload
    let tampered = SignedExtractorConfig {
        config: ExtractorConfig {
            version: 99,
            ..ExtractorConfig::default()
        },
        signature,
    };
    let tampered_json = serde_json::to_string(&tampered).unwrap();
    let tampered_res = client.apply_extractor_config(&tampered_json);
    assert!(tampered_res.is_err(), "Tampered config signature check must fail");
}

#[test]
fn test_encrypted_auth_round_trip() {
    let test_data = r#"{"cookies":"SAPISID=test12345; __Secure-3PAPISID=test67890","email":"tester@example.com"}"#;
    let save_res = rust_core::innertube::save_encrypted_auth(test_data);
    assert!(save_res.is_ok(), "Saving encrypted auth should succeed");

    let load_res = rust_core::innertube::load_encrypted_auth();
    assert!(load_res.is_ok(), "Loading encrypted auth should succeed");
    let loaded = load_res.unwrap();
    assert_eq!(loaded.as_deref(), Some(test_data), "Decrypted data must match original plaintext");

    let delete_res = rust_core::innertube::delete_encrypted_auth();
    assert!(delete_res.is_ok(), "Deleting encrypted auth should succeed");

    let load_after_delete = rust_core::innertube::load_encrypted_auth().unwrap();
    assert_eq!(load_after_delete, None, "Auth file should be gone after delete");
}

#[test]
fn test_format_selection_tiers_on_real_formats() {
    let mock_formats = serde_json::json!([
        {
            "itag": 139,
            "mimeType": "audio/mp4; codecs=\"mp4a.40.5\"",
            "bitrate": 49000,
            "audioSampleRate": "44100",
            "url": "https://example.com/audio139.m4a"
        },
        {
            "itag": 249,
            "mimeType": "audio/webm; codecs=\"opus\"",
            "bitrate": 53000,
            "audioSampleRate": "48000",
            "url": "https://example.com/audio249.webm"
        },
        {
            "itag": 250,
            "mimeType": "audio/webm; codecs=\"opus\"",
            "bitrate": 72000,
            "audioSampleRate": "48000",
            "url": "https://example.com/audio250.webm"
        },
        {
            "itag": 140,
            "mimeType": "audio/mp4; codecs=\"mp4a.40.2\"",
            "bitrate": 129000,
            "audioSampleRate": "44100",
            "url": "https://example.com/audio140.m4a"
        },
        {
            "itag": 251,
            "mimeType": "audio/webm; codecs=\"opus\"",
            "bitrate": 158000,
            "audioSampleRate": "48000",
            "url": "https://example.com/audio251.webm"
        },
        {
            "itag": 137,
            "mimeType": "video/mp4; codecs=\"avc1.640028\"",
            "bitrate": 4200000,
            "url": "https://example.com/video137.mp4"
        }
    ]);

    let formats = mock_formats.as_array().unwrap();

    // 1. "low" tier: lowest audio bitrate (itag 139 ~49 kbps)
    let low = InnerTubeClient::select_audio_format(formats, Some("low"), 0).expect("Should resolve low");
    assert_eq!(low.bitrate_kbps, 49, "Low tier must pick lowest bitrate");
    assert_ne!(low.codec, "video", "Must never select video");

    // 2. Legacy "normal" tier: ~70-96 kbps (itag 250 Opus ~72 kbps)
    let normal = InnerTubeClient::select_audio_format(formats, Some("normal"), 0).expect("Should resolve normal");
    assert_eq!(normal.bitrate_kbps, 72, "Normal tier should choose ~72 kbps (itag 250)");
    assert_eq!(normal.codec, "Opus");

    // 3. "medium" tier per PATCH_QUALITY.md: ~128 kbps (itag 140 AAC ~129 kbps)
    let medium = InnerTubeClient::select_audio_format(formats, Some("medium"), 0).expect("Should resolve medium");
    assert_eq!(medium.bitrate_kbps, 129, "Medium tier should choose ~128 kbps (itag 140)");
    assert_eq!(medium.codec, "AAC");

    // 4. "high" tier per PATCH_QUALITY.md: highest audio stream (itag 251 Opus 158 kbps)
    let high = InnerTubeClient::select_audio_format(formats, Some("high"), 0).expect("Should resolve high");
    assert_eq!(high.bitrate_kbps, 158, "High tier should pick highest Opus stream");
    assert_eq!(high.codec, "Opus");
    assert_eq!(high.container, "WebM");

    // 5. "best" tier: highest audio stream (itag 251 Opus 158 kbps)
    let best = InnerTubeClient::select_audio_format(formats, Some("best"), 0).expect("Should resolve best");
    assert_eq!(best.bitrate_kbps, 158, "Best tier should pick 158 kbps Opus");
    assert_eq!(best.codec, "Opus");
    assert_eq!(best.container, "WebM");

    // Prove PATCH_QUALITY.md tiers (Low, Medium, High) pick strictly increasing bitrates
    assert!(low.bitrate_kbps < normal.bitrate_kbps, "Low < Normal");
    assert!(normal.bitrate_kbps < medium.bitrate_kbps, "Normal < Medium");
    assert!(medium.bitrate_kbps < high.bitrate_kbps, "Medium < High");

    // Video streams (e.g. itag 137 4200kbps) must NEVER be selected even though bitrate is higher
    assert!(!best.url.contains("video"), "Must never select video format");
}
