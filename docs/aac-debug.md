# AAC Playback & Demuxer Diagnostic Report (Part B)

## 1. Stream Format & Container Inspection
Evidence collected from live InnerTube `resolve_stream` queries and raw byte header inspections for YouTube Music AAC streams (e.g. video `dQw4w9WgXcQ`):

- **Selected Itag**: `140`
- **MIME Type**: `audio/mp4; codecs="mp4a.40.2"` (AAC-LC, Object Type 2)
- **Audio Channels**: `2` (Stereo)
- **Sample Rate**: `44100 Hz`
- **Nominal Bitrate**: `128 kbps` (actual: `129-130 kbps`)
- **Content-Length**: `3,449,447` bytes (~3.29 MiB)
- **Duration**: `213.089 s`
- **Range Requests**: HTTP 206 Partial Content verified with `bytes=0-262143` chunk requests.

## 2. Top-Level MP4 Box Layout
Byte-level inspection of the stream header reveals:
- **0x00000000 [size 24]**: `ftyp` (Major brand: `dash`, minor: 0, compatible: `iso6`, `mp41`)
- **0x00000018 [size 699]**: `moov` (Contains `mvhd`, `trak`, `mdia`, `minf`, `stbl`, `esds` with AAC AudioSpecificConfig; 0 sample entries in `stts`/`stsz`)
- **0x000002D3 [size 296]**: `sidx` (Segment Index box: maps presentation timestamps to subsegment byte ranges for seeking)
- **0x000003FB [size 1816]**: `moof` (Movie Fragment box: `mfhd`, `traf`, `tfhd`, `tfdt`, `trun`)
- **0x00000B13 [size 160267]**: `mdat` (Media Data chunk for first fragment)

**Finding**: The stream is definitively a **fragmented MP4** (`moof` boxes present, samples partitioned into sequential Movie Fragments).

## 3. Demuxer & Codec Capabilities (Symphonia 0.5.4)
- **Demuxer**: Symphonia's `isomp4` format reader.
- **Fragmented MP4 Support**: Symphonia 0.5.4 natively parses fragmented MP4 (`moof` + `mdat`) and uses the `sidx` box for coarse time seeking.
- **Probe Requirements**: Symphonia requires a format hint with extension `"M4A"` (or `"MP4"`) to dispatch to `isomp4` without reading past the initial header.
- **Verification**: Verified via test `test_symphonia_fmp4_seek`:
  - Initial probe: SUCCEEDED (1 track, `CodecType(4100)` = AAC).
  - Packet decode: Packets `ts=0`, `ts=1024`, `ts=2048` decoded cleanly (2048 interleaved f32 samples each).
  - Seek to 30.0s: Succeeded with `SeekedTo { actual_ts: 1321984 }` (~29.98s), subsequent packets contiguous at `ts=1323008`, `ts=1324032`.

## 4. Root Cause of Freezing / 0:00 Play Icon Symptom
1. **Synchronous Blocking Fallback**: If probe failed or format detection hesitated, `download_to_temp_file` blocked synchronously on the worker thread for up to 30 seconds downloading the entire 3.5 MB stream before returning.
2. **Prebuffering Inactivity**: While `is_prebuffering` was true (`PREBUFFER_TARGET_SAMPLES` = 192,000 samples / 2.17s), audio callbacks output silence and `position_ms` remained 0. If buffer fill lagged, the UI remained at 0:00 with the play button showing because `isPlaying` was false.
3. **Asynchronous Control Channel Delay**: `seek_track` lacked `#[flutter_rust_bridge::frb(sync)]`, causing Dart to dispatch seeks asynchronously rather than instantly setting atomic seek registers.
4. **Error Recovery Missing**: On network failure or stream expiry, the player stalled in error state without auto-skipping to the next track.

## 5. Architectural Fixes
1. Ensure `AudioDecoder::new` always provides `hint.with_extension("M4A")` for AAC/MP4 streams.
2. Optimize prebuffer threshold to 48,000 samples (~0.5s) for instant playback start (<2s).
3. Mark `seek_track` as `#[flutter_rust_bridge::frb(sync)]` for immediate atomic registration.
4. Add non-blocking control command channel and automatic skip-on-error behavior in `PlayerController`.
