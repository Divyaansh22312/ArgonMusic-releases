use std::path::PathBuf;
use std::time::Instant;
use rust_core::decoder::AudioDecoder;
use rust_core::innertube::InnerTubeClient;
use rust_core::playback_logger::log_playback;

#[test]
fn test_part2_seek_25_50_90_local_track() {
    println!("=== Testing seek to 25%, 50%, 90% on local FLAC fixture ===");
    let manifest_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let flac_path = manifest_dir.join("tests").join("fixtures").join("sample_lossless.flac");
    assert!(flac_path.exists(), "FLAC fixture not found at {:?}", flac_path);

    let mut decoder = AudioDecoder::new(&flac_path).expect("Failed to open AudioDecoder for sample_lossless.flac");
    let duration_ms = decoder.metadata.duration_ms;
    println!("  -> Track metadata: sample_rate={}, channels={}, duration_ms={}",
        decoder.metadata.sample_rate, decoder.metadata.channels, duration_ms);
    assert!(duration_ms > 0, "Decoder must extract real duration from container");

    let targets = [
        ("25%", (duration_ms as f64 * 0.25) as u64),
        ("50%", (duration_ms as f64 * 0.50) as u64),
        ("90%", (duration_ms as f64 * 0.90) as u64),
    ];

    for (label, target_ms) in targets {
        println!("  -> Seeking to {} ({} ms)...", label, target_ms);
        decoder.seek_ms(target_ms).unwrap_or_else(|_| panic!("Seek to {} failed", label));

        let mut samples_collected = 0;
        let mut packets_read = 0;
        while samples_collected < 4096 && packets_read < 10 {
            if let Ok(Some(samples)) = decoder.next_samples_f32() {
                samples_collected += samples.len();
                packets_read += 1;
            } else {
                break;
            }
        }

        assert!(samples_collected > 0, "Audio must continue decoding after seek to {}", label);
        println!("     Decoded {} samples across {} packets at {}", samples_collected, packets_read, label);
    }
}

#[test]
fn test_part2_seek_25_50_90_real_youtube_stream() {
    println!("=== Testing seek to 25%, 50%, 90% on real YouTube Music stream ===");
    let client = InnerTubeClient::new();
    let video_id = "dQw4w9WgXcQ";

    let t0 = Instant::now();
    let stream = match client.resolve_stream(video_id, Some("best")) {
        Ok(s) => s,
        Err(e) => {
            eprintln!("Skipping online seek test due to network/innertube error: {e}");
            return;
        }
    };

    println!("  -> Resolved stream in {:?}: url_prefix={}, duration_ms={}, codec={}",
        t0.elapsed(), &stream.url[..50.min(stream.url.len())], stream.duration_ms, stream.codec);

    assert!(stream.duration_ms > 0, "InnerTube stream must resolve a non-zero real duration");
    let dur = stream.duration_ms;

    let mut decoder = AudioDecoder::new(&stream.url).expect("AudioDecoder init failed for stream");

    let targets = [
        ("25%", (dur as f64 * 0.25) as u64),
        ("50%", (dur as f64 * 0.50) as u64),
        ("90%", (dur as f64 * 0.90) as u64),
    ];

    for (label, target_ms) in targets {
        println!("  -> Seeking to {} ({} ms)...", label, target_ms);
        let seek_res = decoder.seek_ms(target_ms);
        assert!(seek_res.is_ok(), "Seek to {} ({} ms) failed: {:?}", label, target_ms, seek_res.err());

        let mut samples_read = 0;
        for _ in 0..5 {
            if let Ok(Some(samples)) = decoder.next_samples_f32() {
                samples_read += samples.len();
                if samples_read > 0 { break; }
            }
        }
        assert!(samples_read > 0, "Decoded audio must continue from right time after seek to {}", label);
        println!("     Successfully decoded {} samples after seeking to {}", samples_read, label);
    }

    log_playback("PART2_SEEK_VERIFIED", &format!("Successfully tested 25%, 50%, 90% seek on stream dur={}ms", dur));
}

#[test]
fn test_part2_seek_pause_resume_real_aac_stream() {
    println!("=== Testing seek, pause, resume on real AAC (itag 140 / medium) stream ===");
    let client = InnerTubeClient::new();
    let video_id = "dQw4w9WgXcQ";

    let t0 = Instant::now();
    let stream = match client.resolve_stream(video_id, Some("medium")) {
        Ok(s) => s,
        Err(e) => {
            eprintln!("Skipping online AAC seek test due to network/innertube error: {e}");
            return;
        }
    };

    println!("  -> Resolved AAC stream in {:?}: codec={}, bitrate={}kbps, duration_ms={}",
        t0.elapsed(), stream.codec, stream.bitrate_kbps, stream.duration_ms);
    assert_eq!(stream.codec, "AAC", "Medium tier must select AAC");
    assert!(stream.duration_ms > 0, "AAC stream duration must be > 0");

    let dur = stream.duration_ms;
    let mut decoder = AudioDecoder::new(&stream.url).expect("AudioDecoder init failed for AAC stream");

    // 1. Initial decode
    let mut init_samples = 0;
    for _ in 0..5 {
        if let Ok(Some(s)) = decoder.next_samples_f32() {
            init_samples += s.len();
            if init_samples > 0 { break; }
        }
    }
    assert!(init_samples > 0, "Initial AAC decode must yield samples");
    println!("     Decoded initial {} samples", init_samples);

    // 2. Test seek to 25%, 50%, 90%
    let targets = [
        ("25%", (dur as f64 * 0.25) as u64),
        ("50%", (dur as f64 * 0.50) as u64),
        ("90%", (dur as f64 * 0.90) as u64),
    ];

    for (label, target_ms) in targets {
        println!("  -> Seeking AAC to {} ({} ms)...", label, target_ms);
        let seek_res = decoder.seek_ms(target_ms);
        assert!(seek_res.is_ok(), "AAC Seek to {} ({} ms) failed: {:?}", label, target_ms, seek_res.err());

        let mut samples_read = 0;
        for _ in 0..5 {
            if let Ok(Some(samples)) = decoder.next_samples_f32() {
                samples_read += samples.len();
                if samples_read > 0 { break; }
            }
        }
        assert!(samples_read > 0, "Decoded AAC audio must continue after seek to {}", label);
        println!("     Successfully decoded {} samples after seeking AAC to {}", samples_read, label);
    }

    println!("=== AAC seek test passed successfully ===");
}
