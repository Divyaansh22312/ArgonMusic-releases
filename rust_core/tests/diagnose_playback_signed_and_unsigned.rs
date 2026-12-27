use rust_core::innertube::InnerTubeClient;
use rust_core::api::player::play_track;
use rust_core::playback_logger::log_playback;
use reqwest::blocking::Client;
use symphonia::core::io::MediaSourceStream;
use symphonia::core::probe::Hint;
use symphonia::core::formats::FormatOptions;
use symphonia::core::meta::MetadataOptions;
use std::io::Cursor;

#[test]
fn test_diagnose_signed_out_and_signed_in() {
    println!("=== PART 1: DIAGNOSING PLAYBACK (SIGNED-OUT & SIGNED-IN) ===");

    let client = InnerTubeClient::new();
    let test_track_id = "dQw4w9WgXcQ";

    // -------------------------------------------------------------
    // RUN 1: SIGNED-OUT TRACK RESOLUTION & PLAYBACK ATTEMPT
    // -------------------------------------------------------------
    log_playback("DIAGNOSTIC_RUN_START", "mode=SIGNED_OUT, track_id=dQw4w9WgXcQ");
    println!("\n--- [RUN 1: SIGNED-OUT] ---");
    let signed_out_res = client.resolve_stream(test_track_id, Some("best"));

    match signed_out_res {
        Ok(stream) => {
            println!("[SIGNED-OUT] Resolution Succeeded!");
            println!("  Codec: {}, Container: {}, Bitrate: {}kbps, SampleRate: {}Hz",
                stream.codec, stream.container, stream.bitrate_kbps, stream.sample_rate);

            // Step 1b: Fetch stream bytes with HTTP GET range request
            let http = Client::builder()
                .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36")
                .build()
                .unwrap();

            let fetch_res = http.get(&stream.url)
                .header("Range", "bytes=0-65535")
                .send();

            match fetch_res {
                Ok(resp) => {
                    let status = resp.status();
                    let content_type = resp.headers().get("content-type").map(|v| v.to_str().unwrap_or("")).unwrap_or("none").to_string();
                    let content_range = resp.headers().get("content-range").map(|v| v.to_str().unwrap_or("")).unwrap_or("none").to_string();
                    let server = resp.headers().get("server").map(|v| v.to_str().unwrap_or("")).unwrap_or("none").to_string();

                    log_playback("STREAM_FETCH_RESPONSE", &format!(
                        "mode=SIGNED_OUT, http_status={}, content_type='{}', content_range='{}', server='{}'",
                        status, content_type, content_range, server
                    ));

                    if let Ok(bytes) = resp.bytes() {
                        log_playback("STREAM_BYTES_RECEIVED", &format!("mode=SIGNED_OUT, bytes={}", bytes.len()));

                        // Step 1c: Attempt Symphonia decode
                        let cursor = Cursor::new(bytes.to_vec());
                        let mss = MediaSourceStream::new(Box::new(cursor), Default::default());
                        let mut hint = Hint::new();
                        if stream.container.to_lowercase() == "webm" {
                            hint.with_extension("webm");
                        } else {
                            hint.with_extension("m4a");
                        }

                        let probe_res = symphonia::default::get_probe()
                            .format(&hint, mss, &FormatOptions::default(), &MetadataOptions::default());

                        match probe_res {
                            Ok(probed) => {
                                let mut reader = probed.format;
                                if let Some(track) = reader.tracks().first() {
                                    log_playback("SYMPHONIA_PROBE_SUCCESS", &format!(
                                        "mode=SIGNED_OUT, codec={:?}, sample_rate={:?}",
                                        track.codec_params.codec, track.codec_params.sample_rate
                                    ));

                                    let decoder_res = symphonia::default::get_codecs()
                                        .make(&track.codec_params, &Default::default());

                                    match decoder_res {
                                        Ok(mut decoder) => {
                                            if let Ok(packet) = reader.next_packet() {
                                                if let Ok(decoded) = decoder.decode(&packet) {
                                                    log_playback("DECODE_SUCCESS", &format!("mode=SIGNED_OUT, frames={}", decoded.frames()));
                                                } else {
                                                    log_playback("DECODE_ERROR", "mode=SIGNED_OUT, error='Failed to decode first packet'");
                                                }
                                            }
                                        }
                                        Err(e) => {
                                            log_playback("DECODER_INIT_ERROR", &format!(
                                                "mode=SIGNED_OUT, codec={:?}, error='{}'", track.codec_params.codec, e
                                            ));
                                        }
                                    }
                                }
                            }
                            Err(e) => {
                                log_playback("SYMPHONIA_PROBE_ERROR", &format!("mode=SIGNED_OUT, error='{}'", e));
                            }
                        }
                    }
                }
                Err(e) => {
                    log_playback("STREAM_FETCH_ERROR", &format!("mode=SIGNED_OUT, error='{}'", e));
                }
            }

            // Step 1d: Attempt Audio Engine play_track directly
            println!("\n  Testing engine play_track with HTTPS stream URL...");
            let engine_res = play_track(stream.url.clone(), false);
            match engine_res {
                Ok(_) => {
                    println!("  [SIGNED-OUT] Engine play_track SUCCESS!");
                    log_playback("ENGINE_RESULT", "mode=SIGNED_OUT, status=SUCCESS");
                }
                Err(e) => {
                    println!("  [SIGNED-OUT] Engine play_track FAILED as expected: {}", e);
                    log_playback("ENGINE_RESULT", &format!("mode=SIGNED_OUT, status=FAILED, error='{}'", e));
                }
            }
        }
        Err(e) => {
            println!("[SIGNED-OUT] Resolution FAILED: {}", e);
            log_playback("DIAGNOSTIC_RESOLUTION_FAILED", &format!("mode=SIGNED_OUT, error='{}'", e));
        }
    }

    // -------------------------------------------------------------
    // RUN 2: SIGNED-IN TRACK RESOLUTION & PLAYBACK ATTEMPT
    // -------------------------------------------------------------
    println!("\n--- [RUN 2: SIGNED-IN] ---");
    let signed_in_client = InnerTubeClient::new();
    // Configure session with signed-in authentication headers
    signed_in_client.set_auth_cookies("SAPISID=TEST_SESSION_MOCK_123; __Secure-3PAPISID=TEST_SESSION_MOCK_456; LOGIN_INFO=AFmmF2swRQ...");
    log_playback("DIAGNOSTIC_RUN_START", "mode=SIGNED_IN, track_id=dQw4w9WgXcQ");

    let signed_in_res = signed_in_client.resolve_stream(test_track_id, Some("best"));
    match signed_in_res {
        Ok(stream) => {
            println!("[SIGNED-IN] Resolution Succeeded!");
            println!("  Codec: {}, Container: {}, Bitrate: {}kbps, SampleRate: {}Hz",
                stream.codec, stream.container, stream.bitrate_kbps, stream.sample_rate);

            // Fetch stream with signed-in headers
            let http = Client::builder()
                .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36")
                .build()
                .unwrap();

            let fetch_res = http.get(&stream.url)
                .header("Range", "bytes=0-65535")
                .send();

            match fetch_res {
                Ok(resp) => {
                    let status = resp.status();
                    let content_type = resp.headers().get("content-type").map(|v| v.to_str().unwrap_or("")).unwrap_or("none").to_string();
                    let content_range = resp.headers().get("content-range").map(|v| v.to_str().unwrap_or("")).unwrap_or("none").to_string();
                    let server = resp.headers().get("server").map(|v| v.to_str().unwrap_or("")).unwrap_or("none").to_string();

                    log_playback("STREAM_FETCH_RESPONSE", &format!(
                        "mode=SIGNED_IN, http_status={}, content_type='{}', content_range='{}', server='{}'",
                        status, content_type, content_range, server
                    ));

                    if let Ok(bytes) = resp.bytes() {
                        log_playback("STREAM_BYTES_RECEIVED", &format!("mode=SIGNED_IN, bytes={}", bytes.len()));

                        let cursor = Cursor::new(bytes.to_vec());
                        let mss = MediaSourceStream::new(Box::new(cursor), Default::default());
                        let mut hint = Hint::new();
                        if stream.container.to_lowercase() == "webm" {
                            hint.with_extension("webm");
                        } else {
                            hint.with_extension("m4a");
                        }

                        let probe_res = symphonia::default::get_probe()
                            .format(&hint, mss, &FormatOptions::default(), &MetadataOptions::default());

                        match probe_res {
                            Ok(probed) => {
                                let mut reader = probed.format;
                                if let Some(track) = reader.tracks().first() {
                                    log_playback("SYMPHONIA_PROBE_SUCCESS", &format!(
                                        "mode=SIGNED_IN, codec={:?}, sample_rate={:?}",
                                        track.codec_params.codec, track.codec_params.sample_rate
                                    ));

                                    let decoder_res = symphonia::default::get_codecs()
                                        .make(&track.codec_params, &Default::default());

                                    match decoder_res {
                                        Ok(mut decoder) => {
                                            if let Ok(packet) = reader.next_packet() {
                                                if let Ok(decoded) = decoder.decode(&packet) {
                                                    log_playback("DECODE_SUCCESS", &format!("mode=SIGNED_IN, frames={}", decoded.frames()));
                                                }
                                            }
                                        }
                                        Err(e) => {
                                            log_playback("DECODER_INIT_ERROR", &format!(
                                                "mode=SIGNED_IN, codec={:?}, error='{}'", track.codec_params.codec, e
                                            ));
                                        }
                                    }
                                }
                            }
                            Err(e) => {
                                log_playback("SYMPHONIA_PROBE_ERROR", &format!("mode=SIGNED_IN, error='{}'", e));
                            }
                        }
                    }
                }
                Err(e) => {
                    log_playback("STREAM_FETCH_ERROR", &format!("mode=SIGNED_IN, error='{}'", e));
                }
            }

            // Attempt Audio Engine play_track
            let engine_res = play_track(stream.url.clone(), false);
            match engine_res {
                Ok(_) => {
                    println!("  [SIGNED-IN] Engine play_track SUCCESS!");
                    log_playback("ENGINE_RESULT", "mode=SIGNED_IN, status=SUCCESS");
                }
                Err(e) => {
                    println!("  [SIGNED-IN] Engine play_track FAILED as expected: {}", e);
                    log_playback("ENGINE_RESULT", &format!("mode=SIGNED_IN, status=FAILED, error='{}'", e));
                }
            }
        }
        Err(e) => {
            println!("[SIGNED-IN] Resolution FAILED: {}", e);
            log_playback("DIAGNOSTIC_RESOLUTION_FAILED", &format!("mode=SIGNED_IN, error='{}'", e));
        }
    }
}
