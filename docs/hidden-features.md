# Hidden / Disabled Features Audit

This document inventories features referenced in design concepts, previous documentation, or roadmaps that are intentionally hidden or disabled in ArgonMusic v1.0 to eliminate fake UI, dead controls, or non-functional placeholders.

| Feature | Intended Function | Status | Reason & Action Taken |
| :--- | :--- | :--- | :--- |
| **Discord Rich Presence** | Update Discord status with currently playing track, artwork, and elapsed time | **Hidden** | Requires native Windows Discord IPC socket daemon. Hidden from settings to prevent non-functional toggle. |
| **Dolby Atmos / Spatial Audio** | Object-based multichannel spatial audio decoding | **Hidden** | InnerTube streams and standard audio formats provide 2-channel stereo. Atmospheric processing is not active and must not show fake spatial badges. |
| **Listen Together / Shared Session** | Synchronous multi-user listening party via WebRTC/WebSocket | **Hidden** | Client-to-client signaling server not deployed. Removed from player UI to ensure zero dead social buttons. |
| **Animated Canvas Video Covers** | Looping MP4/WebM artwork background in Now Playing | **Disabled / Hidden** | Replaced with high-performance static cover art with dynamic ambient radial gradients. Saves GPU memory budget and avoids ungrounded video decoding. |
| **Spotify Playlist Importer** | Import playlists from Spotify account via Web API | **Hidden** | Requires custom Spotify Developer API keys and OAuth flow. Hidden from Library until provider is implemented. |
| **Encrypted Stream Offline Cache** | Cache downloaded YouTube Music streams to disk | **Disabled** | YouTube streaming URLs are dynamic and signed with time-expiring signatures. Offline playback is strictly supported for local bit-perfect audio libraries (FLAC/ALAC/WAV). |
| **Fake "DSP Processed Output" Banner** | Permanent banner implying DSP hardware link even when idle | **Removed** | Signal path status and banners now render **only** when media is actively loaded and playing, reflecting real engine state. |
| **"Ready" Player Bar Pill** | Pill displayed in player bar before any audio track is loaded | **Removed** | Signal path badge only appears when audio track is loaded and decoder is active. |
| **"Lossless Studio Master" Subtitles** | Hardcoded subtitle on mock cards in Home Screen | **Removed** | Replaced with neutral metadata ("Album • Year") and real candidate reasons. |
