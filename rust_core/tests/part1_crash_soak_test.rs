use std::fs;
use std::sync::atomic::Ordering;
use std::time::{Duration, Instant};
use rust_core::crash_handler::{catch_ffi, catch_ffi_val, init_crash_handler};
use rust_core::pipeline::AudioPipeline;
use rust_core::innertube::YTM_CLIENT;

#[test]
fn test_ffi_panic_catch_and_log() {
    init_crash_handler();

    // Verify panic in FFI is caught and converted to Err string without aborting
    let result: Result<i32, String> = catch_ffi("test_panicking_ffi", || {
        panic!("Simulated critical panic inside FFI entry point");
    });

    assert!(result.is_err(), "Panicking FFI should return Err");
    let err_msg = result.unwrap_err();
    assert!(err_msg.contains("Simulated critical panic inside FFI entry point"),
        "Error message must contain original panic message");

    // Verify catch_ffi_val returns default value on panic
    let val = catch_ffi_val("test_panicking_val", 42, || {
        panic!("Simulated value panic");
    });
    assert_eq!(val, 42, "catch_ffi_val should return fallback default");

    // Verify crash.log exists and contains the panic record
    let path = rust_core::crash_handler::crash_log_path();
    let crash_log = fs::read_to_string(&path).unwrap_or_default();
    assert!(crash_log.contains("Simulated critical panic inside FFI entry point"),
        "logs/crash.log at {:?} must contain the panic log entry", path);
}

#[test]
fn test_mutex_non_poisoning_after_panic() {
    use parking_lot::Mutex;
    use std::sync::Arc;

    let mtx = Arc::new(Mutex::new(100));
    let mtx_clone = mtx.clone();

    let _ = std::thread::spawn(move || {
        let _guard = mtx_clone.lock();
        panic!("Thread panics while holding mutex");
    }).join();

    // parking_lot mutex should NOT be poisoned and must be immediately lockable
    let mut guard = mtx.lock();
    assert_eq!(*guard, 100);
    *guard = 200;
    assert_eq!(*guard, 200);
}

#[test]
fn test_pipeline_device_close_while_consuming() {
    let pipeline = AudioPipeline::new();

    // Attempt rapid play, read, stop, and drop cycles
    for _ in 0..10 {
        pipeline.play();
        let mut buffer = vec![0.0f32; 1024];
        pipeline.read_output_samples(&mut buffer);
        pipeline.stop();
        pipeline.read_output_samples(&mut buffer);
    }
}

#[test]
fn test_soak_track_cycling_and_seeking() {
    init_crash_handler();

    println!("\n========================================================");
    println!("PART 1: SOAK & STABILITY TEST (TRACKS, SEEDS, TIERS, AUTH)");
    println!("========================================================\n");

    let test_tracks = [
        ("kJQP7kiw5Fk", "best"),
        ("dQw4w9WgXcQ", "normal"),
        ("JGwWNGJdvx8", "low"),
    ];

    let start_time = Instant::now();
    let mut total_cycles = 0;

    for round in 1..=3 {
        println!("--> Soak Round {round}/3 executing...");

        for (video_id, tier) in &test_tracks {
            // 1. Resolve stream
            let res = YTM_CLIENT.resolve_stream(video_id, Some(tier));
            if let Ok(stream_res) = res {
                let pipeline = AudioPipeline::new();
                if let Ok(_meta) = pipeline.load_file(&stream_res.url, false) {
                    pipeline.play();

                    // Prebuffer wait
                    let prebuf_start = Instant::now();
                    while pipeline.is_prebuffering.load(Ordering::Relaxed) && prebuf_start.elapsed() < Duration::from_secs(5) {
                        std::thread::sleep(Duration::from_millis(20));
                    }

                    // Read 200 periods (~2 seconds audio)
                    let mut buf = vec![0.0f32; 1024];
                    for _ in 0..200 {
                        pipeline.read_output_samples(&mut buf);
                        std::thread::sleep(Duration::from_millis(1));
                    }

                    // Seek to 30 seconds
                    let _ = pipeline.seek(30_000);
                    let seek_wait = Instant::now();
                    while pipeline.is_prebuffering.load(Ordering::Relaxed) && seek_wait.elapsed() < Duration::from_secs(5) {
                        std::thread::sleep(Duration::from_millis(20));
                    }

                    // Read another 200 periods
                    for _ in 0..200 {
                        pipeline.read_output_samples(&mut buf);
                        std::thread::sleep(Duration::from_millis(1));
                    }

                    // Volume adjust
                    pipeline.set_volume(0.8);
                    pipeline.set_volume(1.0);

                    // Pause / Resume
                    pipeline.pause();
                    pipeline.play();

                    pipeline.stop();
                    total_cycles += 1;
                }
            }

            // Auth simulation
            YTM_CLIENT.set_auth_cookies("VISITOR_INFO1_LIVE=test; SAPISID=dummy_sapisid_token_test;");
            assert!(YTM_CLIENT.is_authenticated());
            YTM_CLIENT.clear_auth();
            assert!(!YTM_CLIENT.is_authenticated());
        }
    }

    let elapsed = start_time.elapsed();
    println!("Soak cycle finished successfully in {:.2?} (Total track cycles: {})", elapsed, total_cycles);
    assert!(total_cycles > 0, "Soak test should have completed multiple track cycles");
}
