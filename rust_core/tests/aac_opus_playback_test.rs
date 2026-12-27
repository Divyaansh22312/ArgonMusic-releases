use rust_core::innertube::InnerTubeClient;
use rust_core::pipeline::AudioPipeline;
use std::time::Instant;

#[test]
fn test_real_aac_playback_seek_and_controls() {
    let client = InnerTubeClient::new();
    let stream = client.resolve_stream("dQw4w9WgXcQ", Some("medium"))
        .expect("Failed to resolve medium tier AAC stream");

    assert_eq!(stream.codec, "AAC", "Expected AAC codec for medium tier");
    println!("AAC URL resolved: {}", &stream.url[..80]);

    let pipeline = AudioPipeline::new();
    let start_time = Instant::now();

    // 1. Load stream: must complete within reasonable network time (<60s)
    let meta = pipeline.load_file(&stream.url, false).expect("load_file failed for AAC stream");
    let load_dur = start_time.elapsed();
    println!("AAC load_file succeeded in {:.2?}s: {:?}", load_dur, meta);
    assert!(load_dur.as_secs() < 60, "AAC load_file took >= 60s (too slow)");

    // Start playback
    pipeline.play();

    // 2. Play start check: audio frames must be available within 5 seconds (fails if stays at 0:00 > 10s)
    let play_start = Instant::now();
    let mut got_samples = false;
    let mut buf = vec![0.0f32; 1024];

    while play_start.elapsed().as_secs() < 10 {
        pipeline.read_output_samples(&mut buf);
        if buf.iter().any(|&s| s.abs() > 1e-6) {
            got_samples = true;
            break;
        }
        std::thread::sleep(std::time::Duration::from_millis(50));
    }
    assert!(got_samples, "Player stayed at 0:00 (silent) for more than 10 seconds after play!");
    println!("AAC playback started and emitting samples within {:.2?}s", play_start.elapsed());

    // 3. Pause / Resume check
    pipeline.pause();
    std::thread::sleep(std::time::Duration::from_millis(50));
    pipeline.read_output_samples(&mut buf);
    assert!(buf.iter().all(|&s| s == 0.0), "Output must be silence when paused");

    pipeline.play();
    std::thread::sleep(std::time::Duration::from_millis(100));

    // 4. Seek to 25%, 50%, 90%
    let dur_ms = if meta.duration_ms > 0 { meta.duration_ms } else { 213000 };
    let seek_targets = [
        (dur_ms * 25) / 100, // 25%
        (dur_ms * 50) / 100, // 50%
        (dur_ms * 90) / 100, // 90%
    ];

    for &target_ms in &seek_targets {
        let seek_start = Instant::now();
        pipeline.seek(target_ms).expect("seek failed");
        assert_eq!(pipeline.position_ms.load(std::sync::atomic::Ordering::Relaxed), target_ms,
            "pipeline position_ms must immediately reflect sought position");

        // Wait for buffer to resume output after seek (allow up to 20s for network range request & prebuffering)
        let mut seek_audio_resumed = false;
        while seek_start.elapsed().as_secs() < 20 {
            pipeline.read_output_samples(&mut buf);
            if buf.iter().any(|&s| s.abs() > 1e-6) {
                seek_audio_resumed = true;
                break;
            }
            std::thread::sleep(std::time::Duration::from_millis(50));
        }
        assert!(seek_audio_resumed, "Audio failed to resume after seeking to {}ms", target_ms);
        println!("Seek to {}ms ({:.0}%) verified in {:.2?}s", target_ms, (target_ms as f64 / dur_ms as f64) * 100.0, seek_start.elapsed());
    }

    pipeline.stop();
}

#[test]
fn test_real_opus_playback_seek_and_controls() {
    let client = InnerTubeClient::new();
    let stream = client.resolve_stream("dQw4w9WgXcQ", Some("high"))
        .expect("Failed to resolve high tier Opus stream");

    assert_eq!(stream.codec, "Opus", "Expected Opus codec for high tier");
    println!("Opus URL resolved: {}", &stream.url[..80]);

    let pipeline = AudioPipeline::new();
    let start_time = Instant::now();

    let meta = pipeline.load_file(&stream.url, false).expect("load_file failed for Opus stream");
    let load_dur = start_time.elapsed();
    println!("Opus load_file succeeded in {:.2?}s: {:?}", load_dur, meta);
    assert!(load_dur.as_secs() < 10, "Opus load_file took >= 10s");

    pipeline.play();

    let play_start = Instant::now();
    let mut got_samples = false;
    let mut buf = vec![0.0f32; 1024];

    while play_start.elapsed().as_secs() < 10 {
        pipeline.read_output_samples(&mut buf);
        if buf.iter().any(|&s| s.abs() > 1e-6) {
            got_samples = true;
            break;
        }
        std::thread::sleep(std::time::Duration::from_millis(50));
    }
    assert!(got_samples, "Opus player stayed at 0:00 for more than 10 seconds!");
    println!("Opus playback started within {:.2?}s", play_start.elapsed());

    // Pause / Resume
    pipeline.pause();
    std::thread::sleep(std::time::Duration::from_millis(50));
    pipeline.read_output_samples(&mut buf);
    assert!(buf.iter().all(|&s| s == 0.0), "Opus output must be silence when paused");

    pipeline.play();
    std::thread::sleep(std::time::Duration::from_millis(100));

    // Seek to 25%, 50%, 90%
    let dur_ms = if meta.duration_ms > 0 { meta.duration_ms } else { 213000 };
    let seek_targets = [
        (dur_ms * 25) / 100,
        (dur_ms * 50) / 100,
        (dur_ms * 90) / 100,
    ];

    for &target_ms in &seek_targets {
        let seek_start = Instant::now();
        pipeline.seek(target_ms).expect("seek failed");
        assert_eq!(pipeline.position_ms.load(std::sync::atomic::Ordering::Relaxed), target_ms);

        let mut seek_audio_resumed = false;
        while seek_start.elapsed().as_secs() < 20 {
            pipeline.read_output_samples(&mut buf);
            if buf.iter().any(|&s| s.abs() > 1e-6) {
                seek_audio_resumed = true;
                break;
            }
            std::thread::sleep(std::time::Duration::from_millis(50));
        }
        assert!(seek_audio_resumed, "Opus audio failed to resume after seeking to {}ms", target_ms);
        println!("Opus seek to {}ms verified in {:.2?}s", target_ms, seek_start.elapsed());
    }

    pipeline.stop();
}
