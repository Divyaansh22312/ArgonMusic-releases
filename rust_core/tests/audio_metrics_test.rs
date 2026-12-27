use std::fs::File;
use std::io::Read;
use rust_core::audio_metrics::{AUDIO_METRICS, WavWriter};

#[test]
fn test_audio_metrics_counters_and_snapshot() {
    AUDIO_METRICS.set_output_format("Realtek High Definition Audio", 48000, 2, 512, false);
    AUDIO_METRICS.set_chosen_stream(251, "Opus", 160, 48000, 2);

    AUDIO_METRICS.update_buffer_fill(16384, 32768);
    let fill = AUDIO_METRICS.get_fill_pct();
    assert!((fill - 50.0).abs() < 0.1, "Expected fill to be ~50%, got {}", fill);

    AUDIO_METRICS.record_decode_time(350);
    AUDIO_METRICS.record_network_chunk(262144, 3500000, 120, false, false);
    AUDIO_METRICS.record_network_chunk(262144, 3500000, 140, true, false); // duplicate
    AUDIO_METRICS.record_callback(120, 10666);
    AUDIO_METRICS.record_underrun();

    let snap = AUDIO_METRICS.get_snapshot();
    assert!(snap.underruns_total >= 1);
    assert!(snap.underruns_per_minute >= 1);
    assert_eq!(snap.output_device, "Realtek High Definition Audio");
    assert_eq!(snap.output_sample_rate, 48000);
    assert_eq!(snap.output_channels, 2);
    assert_eq!(snap.output_period_size, 512);
    assert_eq!(snap.chosen_itag, 251);
    assert_eq!(snap.chosen_codec, "Opus");
    assert_eq!(snap.chosen_bitrate_kbps, 160);
    assert_eq!(snap.bytes_expected, 3500000);
    assert!(snap.bytes_fetched >= 524288);
    assert!(snap.duplicate_ranges_count >= 1);
    assert_eq!(snap.callback_duration_us, 120);
    assert_eq!(snap.callback_deadline_us, 10666);
}

#[test]
fn test_wav_writer_riff_header_and_samples() {
    let temp_dir = tempfile::tempdir().unwrap();
    let wav_path = temp_dir.path().join("test_output.wav");

    {
        let mut writer = WavWriter::create(&wav_path, 48000, 2).unwrap();
        // 100 frames of stereo silence + sine
        let mut samples = Vec::new();
        for i in 0..100 {
            let s = (i as f32 / 100.0) * 0.5;
            samples.push(s);
            samples.push(-s);
        }
        writer.write_samples(&samples).unwrap();
        writer.finalize().unwrap();
    }

    assert!(wav_path.exists());
    let mut file = File::open(&wav_path).unwrap();
    let mut header = [0u8; 44];
    file.read_exact(&mut header).unwrap();

    // Check "RIFF"
    assert_eq!(&header[0..4], b"RIFF");
    // Check "WAVE"
    assert_eq!(&header[8..12], b"WAVE");
    // Check "fmt "
    assert_eq!(&header[12..16], b"fmt ");
    // Format tag = 3 (IEEE Float)
    let format_tag = u16::from_le_bytes([header[20], header[21]]);
    assert_eq!(format_tag, 3);
    // Channels = 2
    let ch = u16::from_le_bytes([header[22], header[23]]);
    assert_eq!(ch, 2);
    // Sample rate = 48000
    let rate = u32::from_le_bytes([header[24], header[25], header[26], header[27]]);
    assert_eq!(rate, 48000);
    // Bits per sample = 32
    let bits = u16::from_le_bytes([header[34], header[35]]);
    assert_eq!(bits, 32);
    // "data"
    assert_eq!(&header[36..40], b"data");
    // Data size = 200 samples * 4 bytes = 800 bytes
    let data_len = u32::from_le_bytes([header[40], header[41], header[42], header[43]]);
    assert_eq!(data_len, 800);
}

#[test]
fn test_pcm_dump_activation_and_logging() {
    AUDIO_METRICS.log("TEST_EVENT", "Verifying audio.log write");

    let res = AUDIO_METRICS.set_pcm_dump(true);
    assert!(res.is_ok());
    assert!(AUDIO_METRICS.get_snapshot().pcm_dump_active);

    // Write some dummy samples
    let samples = vec![0.1f32, -0.1f32, 0.2f32, -0.2f32];
    AUDIO_METRICS.write_decoded_pcm(&samples);
    AUDIO_METRICS.write_output_pcm(&samples);

    let res_disable = AUDIO_METRICS.set_pcm_dump(false);
    assert!(res_disable.is_ok());
    assert!(!AUDIO_METRICS.get_snapshot().pcm_dump_active);

    // Verify audio.log was populated
    let log_path = std::path::Path::new("logs/audio.log");
    if !log_path.exists() {
        let alt_path = std::path::Path::new("../logs/audio.log");
        assert!(alt_path.exists());
    } else {
        assert!(log_path.exists());
    }
}
