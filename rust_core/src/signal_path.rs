use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SignalPathInfo {
    pub source_title: String,
    pub source_format: String,
    pub source_codec: String,
    pub source_container: String,
    pub source_sample_rate: u32,
    pub source_bit_depth: u32,
    pub source_channels: u32,
    pub source_bitrate_kbps: u32,
    pub is_lossless: bool,
    pub decoder_name: String,
    pub processing_stages: Vec<String>,
    pub output_device: String,
    pub output_sample_rate: u32,
    pub output_bit_depth: u32,
    pub is_bit_perfect: bool,
    pub is_exclusive_mode: bool,
    pub status_note: String,
}

impl Default for SignalPathInfo {
    fn default() -> Self {
        Self {
            source_title: "No Media Loaded".to_string(),
            source_format: "-".to_string(),
            source_codec: "".to_string(),
            source_container: "".to_string(),
            source_sample_rate: 0,
            source_bit_depth: 0,
            source_channels: 0,
            source_bitrate_kbps: 0,
            is_lossless: false,
            decoder_name: "Inactive".to_string(),
            processing_stages: vec!["Idle".to_string()],
            output_device: "Default Output Device".to_string(),
            output_sample_rate: 0,
            output_bit_depth: 0,
            is_bit_perfect: false,
            is_exclusive_mode: false,
            status_note: "No media loaded".to_string(),
        }
    }
}
