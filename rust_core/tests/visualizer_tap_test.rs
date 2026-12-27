use rust_core::visualizer_tap::{VisualizerTap, VISUALIZER_BUFFER_SIZE};

#[test]
fn test_visualizer_tap_inactive_by_default() {
    let tap = VisualizerTap::new();
    assert!(!tap.is_active());

    // When inactive, write_samples does nothing
    let samples = [0.5f32, -0.5, 0.25, -0.25];
    tap.write_samples(&samples);

    let mut out = [0.0f32; 4];
    let read_count = unsafe { tap.read_recent_samples(out.as_mut_ptr(), 4) };
    assert_eq!(read_count, 4);
    assert_eq!(out, [0.0, 0.0, 0.0, 0.0]);
}

#[test]
fn test_visualizer_tap_active_write_and_read() {
    let tap = VisualizerTap::new();
    tap.set_active(true);
    assert!(tap.is_active());

    let test_samples: Vec<f32> = (0..128).map(|i| (i as f32) / 128.0).collect();
    tap.write_samples(&test_samples);

    let recent = tap.get_recent_samples_vec(64);
    assert_eq!(recent.len(), 64);
    // Recent 64 samples should match the last 64 written samples: indices 64..128
    for (i, &val) in recent.iter().enumerate().take(64) {
        let expected = ((64 + i) as f32) / 128.0;
        assert!((val - expected).abs() < 1e-6);
    }
}

#[test]
fn test_visualizer_tap_buffer_wrapping() {
    let tap = VisualizerTap::new();
    tap.set_active(true);

    // Write more than VISUALIZER_BUFFER_SIZE samples to force wrap
    let total_samples = VISUALIZER_BUFFER_SIZE + 500;
    let data: Vec<f32> = (0..total_samples).map(|i| i as f32).collect();
    tap.write_samples(&data);

    // Read last 100 samples
    let recent = tap.get_recent_samples_vec(100);
    assert_eq!(recent.len(), 100);
    for (i, &val) in recent.iter().enumerate().take(100) {
        let expected = (total_samples - 100 + i) as f32;
        assert_eq!(val, expected);
    }
}

#[test]
fn test_visualizer_tap_concurrency() {
    use std::sync::Arc;
    use std::thread;

    let tap = Arc::new(VisualizerTap::new());
    tap.set_active(true);

    let tap_writer = tap.clone();
    let writer_handle = thread::spawn(move || {
        let chunk = [0.1f32; 256];
        for _ in 0..100 {
            tap_writer.write_samples(&chunk);
        }
    });

    let tap_reader = tap.clone();
    let reader_handle = thread::spawn(move || {
        let mut read_buf = [0.0f32; 128];
        for _ in 0..100 {
            let n = unsafe { tap_reader.read_recent_samples(read_buf.as_mut_ptr(), 128) };
            assert_eq!(n, 128);
        }
    });

    writer_handle.join().unwrap();
    reader_handle.join().unwrap();
}
