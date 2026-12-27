use std::io::Write;
use sha2::{Digest, Sha256};
use tempfile::NamedTempFile;
use rust_core::decoder::AudioDecoder;
use rust_core::pipeline::AudioPipeline;

/// Generates a valid RIFF/WAV audio file with known raw PCM bytes
fn create_test_wav(sample_rate: u32, channels: u16, bits_per_sample: u16, num_samples: usize) -> (NamedTempFile, Vec<u8>) {
    let mut file = NamedTempFile::new().unwrap();
    let bytes_per_sample = (bits_per_sample / 8) as usize;
    let block_align = channels as usize * bytes_per_sample;
    let byte_rate = sample_rate as usize * block_align;
    let data_len = num_samples * block_align;
    let total_len = 36 + data_len;

    // RIFF header
    file.write_all(b"RIFF").unwrap();
    file.write_all(&(total_len as u32).to_le_bytes()).unwrap();
    file.write_all(b"WAVE").unwrap();

    // fmt subchunk
    file.write_all(b"fmt ").unwrap();
    file.write_all(&16u32.to_le_bytes()).unwrap(); // Subchunk1Size (16 for PCM)
    file.write_all(&1u16.to_le_bytes()).unwrap();  // AudioFormat (1 = PCM)
    file.write_all(&channels.to_le_bytes()).unwrap();
    file.write_all(&sample_rate.to_le_bytes()).unwrap();
    file.write_all(&(byte_rate as u32).to_le_bytes()).unwrap();
    file.write_all(&(block_align as u16).to_le_bytes()).unwrap();
    file.write_all(&bits_per_sample.to_le_bytes()).unwrap();

    // data subchunk
    file.write_all(b"data").unwrap();
    file.write_all(&(data_len as u32).to_le_bytes()).unwrap();

    // Deterministic test audio PCM data
    let mut raw_pcm = Vec::with_capacity(data_len);
    for i in 0..num_samples {
        for ch in 0..channels {
            // Generate distinct values for each sample and channel
            let sample_val = ((i * 17 + (ch as usize) * 31) % 32767) as i16;
            let bytes = sample_val.to_le_bytes();
            raw_pcm.extend_from_slice(&bytes);
        }
    }

    file.write_all(&raw_pcm).unwrap();
    file.flush().unwrap();

    (file, raw_pcm)
}

#[test]
fn test_bit_perfect_pcm_hash_comparison() {
    let sample_rate = 48000;
    let channels = 2;
    let bits_per_sample = 16;
    let num_samples = 4096;

    let (temp_file, expected_pcm) = create_test_wav(sample_rate, channels, bits_per_sample, num_samples);

    let mut decoder = AudioDecoder::new(temp_file.path()).expect("AudioDecoder init failed");
    assert_eq!(decoder.metadata.sample_rate, sample_rate);
    assert_eq!(decoder.metadata.channels, channels as u32);
    assert_eq!(decoder.metadata.bit_depth, bits_per_sample as u32);

    let mut decoded_pcm = Vec::new();
    while let Some(bytes) = decoder.next_raw_pcm_bytes().expect("Failed reading raw PCM") {
        decoded_pcm.extend_from_slice(&bytes);
    }

    // Verify lengths match exactly
    assert_eq!(decoded_pcm.len(), expected_pcm.len(), "Decoded length mismatch!");

    // Compute SHA-256 hashes
    let mut hasher_expected = Sha256::new();
    hasher_expected.update(&expected_pcm);
    let hash_expected = format!("{:x}", hasher_expected.finalize());

    let mut hasher_decoded = Sha256::new();
    hasher_decoded.update(&decoded_pcm);
    let hash_decoded = format!("{:x}", hasher_decoded.finalize());

    println!("Expected SHA-256: {hash_expected}");
    println!("Decoded  SHA-256: {hash_decoded}");

    assert_eq!(hash_decoded, hash_expected, "Bit-perfect hash comparison failed! Decoded PCM differs from source.");
}

#[test]
fn test_pipeline_bit_perfect_and_processed_modes() {
    let (temp_file, _) = create_test_wav(96000, 2, 16, 2048);
    let pipeline = AudioPipeline::new();

    // 1. Bit-perfect mode
    let meta = pipeline.load_file(temp_file.path().to_str().unwrap(), true).expect("Load failed");
    println!("Loaded meta: codec={}, is_lossless={}", meta.codec, meta.is_lossless);
    assert_eq!(meta.sample_rate, 96000);

    let sp_bitperfect = pipeline.signal_path.lock().clone();
    println!("Signal path: is_bit_perfect={}, status_note={}", sp_bitperfect.is_bit_perfect, sp_bitperfect.status_note);
    assert!(sp_bitperfect.is_bit_perfect);
    assert!(sp_bitperfect.processing_stages[0].contains("Bit-perfect"));

    // 2. Processed mode (adjusting volume)
    pipeline.set_volume(0.8);
    let sp_processed = pipeline.signal_path.lock().clone();
    assert!(!sp_processed.is_bit_perfect);
    assert!(sp_processed.status_note.contains("Processed"));
}
