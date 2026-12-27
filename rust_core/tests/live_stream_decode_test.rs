use rust_core::innertube::InnerTubeClient;
use rust_core::decoder::AudioDecoder;

#[test]
fn test_live_stream_fetch_decode_and_seek_to_pcm() {
    let client = InnerTubeClient::new();
    let video_id = "dQw4w9WgXcQ";

    // Step 1: Resolve live stream URL
    println!("[TEST] Resolving live stream for video_id={video_id}...");
    let stream_info = client
        .resolve_stream(video_id, Some("best"))
        .unwrap_or_else(|e| {
            panic!(
                "CRITICAL: InnerTube stream resolution failed or was bot-checked: {e}. Bot-checks are not tolerated."
            )
        });

    assert!(
        stream_info.url.starts_with("https://"),
        "Resolved URL must be HTTPS: {}",
        stream_info.url
    );
    println!(
        "[TEST] Stream successfully resolved! Codec: {}, Bitrate: {}kbps, URL length: {}",
        stream_info.codec,
        stream_info.bitrate_kbps,
        stream_info.url.len()
    );

    // Step 2: Open AudioDecoder with real HTTPS stream URL
    println!("[TEST] Opening AudioDecoder on HTTPS stream...");
    let mut decoder = AudioDecoder::new(&stream_info.url).unwrap_or_else(|e| {
        panic!("Failed to initialize AudioDecoder for HTTPS stream: {e}")
    });

    println!(
        "[TEST] Decoder initialized! Codec: {}, Container: {}, SampleRate: {}Hz, Channels: {}",
        decoder.metadata.codec,
        decoder.metadata.container,
        decoder.metadata.sample_rate,
        decoder.metadata.channels
    );
    assert!(decoder.metadata.sample_rate >= 22050, "Sample rate must be at least 22050Hz");
    assert!(decoder.metadata.channels >= 1, "Must have at least 1 audio channel");

    // Step 3: Decode first megabytes into PCM and assert non-empty audio
    println!("[TEST] Decoding initial frames to 32-bit float PCM...");
    let mut initial_pcm: Vec<f32> = Vec::new();
    let mut packets_read = 0;

    while packets_read < 25 && initial_pcm.len() < 48000 * 2 {
        match decoder.next_samples_f32() {
            Ok(Some(samples)) => {
                initial_pcm.extend_from_slice(&samples);
                packets_read += 1;
            }
            Ok(None) => break,
            Err(e) => panic!("Decode error while reading initial PCM: {e}"),
        }
    }

    assert!(
        !initial_pcm.is_empty(),
        "FATAL: Decoded PCM buffer is empty! No audio samples were decoded."
    );
    let has_audio_energy = initial_pcm.iter().any(|&sample| sample.abs() > 0.0001);
    assert!(
        has_audio_energy,
        "FATAL: Decoded PCM consists entirely of absolute silence!"
    );
    println!(
        "[TEST] Initial decoding verified: decoded {} float PCM samples across {} packets.",
        initial_pcm.len(),
        packets_read
    );

    // Step 4: Seek to the middle of the track (60 seconds / 60,000 ms)
    let seek_target_ms = 60_000;
    println!("[TEST] Seeking to middle of track ({} ms)...", seek_target_ms);
    decoder
        .seek_ms(seek_target_ms)
        .unwrap_or_else(|e| panic!("Seeking to {seek_target_ms}ms failed: {e}"));

    // Step 5: Verify post-seek decoding continues and emits real PCM
    println!("[TEST] Reading post-seek PCM frames...");
    let mut post_seek_pcm: Vec<f32> = Vec::new();
    let mut post_seek_packets = 0;

    while post_seek_packets < 20 && post_seek_pcm.len() < 48000 * 2 {
        match decoder.next_samples_f32() {
            Ok(Some(samples)) => {
                post_seek_pcm.extend_from_slice(&samples);
                post_seek_packets += 1;
            }
            Ok(None) => break,
            Err(e) => panic!("Decode error post-seek: {e}"),
        }
    }

    assert!(
        !post_seek_pcm.is_empty(),
        "FATAL: Post-seek PCM buffer is empty! Decoder stopped emitting samples after seek."
    );
    let post_seek_energy = post_seek_pcm.iter().any(|&sample| sample.abs() > 0.0001);
    assert!(
        post_seek_energy,
        "FATAL: Post-seek PCM consists entirely of absolute silence!"
    );
    println!(
        "[TEST] Post-seek decoding verified: decoded {} float PCM samples across {} packets.",
        post_seek_pcm.len(),
        post_seek_packets
    );
}
