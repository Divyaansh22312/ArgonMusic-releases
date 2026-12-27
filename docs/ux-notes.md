# ArgonMusic UX Notes — Spotify Desktop & Mobile Interaction Patterns

> **Scope**: Visual layouts, component structures, state models, and motion patterns observed from Spotify's public interfaces (desktop, web, mobile).
> **Goal**: Inform the ArgonMusic UI shell and liquid glass dark design system without copying proprietary assets, branding, or code.

---

## 1. Design System & Tokens

### 1.1 Color Tokens
- **Background Base**: `#121212` (Spotify default canvas). ArgonMusic adaptation: True-black `#000000` for OLED with subtle radial ambient glow extracted from current track artwork.
- **Card / Surface**: `#181818` (Elevation 1), `#242424` (Hover / Elevation 2), `#282828` (Active / Selected).
- **Argon Accents**: Argon violet (`#9D4EDD` / `#7B2CBF`) and Argon cyan (`#00F5D4` / `#00BBF9`).
- **Text Hierarchy**:
  - Primary text: `#FFFFFF` (100% opacity)
  - Secondary text / metadata: `#B3B3B3` (~70% opacity)
  - Tertiary / subtle timestamps: `#727272` (~45% opacity)

### 1.2 Spacing & Geometry
- **Grid unit**: 4px base (8px, 16px, 24px, 32px rhythm).
- **Corner radii**:
  - Cards & art: `8px`
  - Floating pills & chips: `500px` (stadium shape)
  - Control circles (Play/Pause, Like): `50%`

---

## 2. Desktop Navigation & Three-Pane Shell

```
+-----------------------------------------------------------------------------------------+
| [Top Nav: Search, Back/Forward, Window Controls]                                       |
+-------------------+-----------------------------------------------+---------------------+
| Sidebar (Left)    | Center Main Content (Scrollable)              | Now Playing (Right) |
| - Home            | - Dynamic gradient header based on album art  | - Large cover art   |
| - Search          | - Contextual action bar (Play, Shuffle, etc.) | - Track & artist    |
| - Library (Tree/  | - Track table / Grid of cards                 | - Synced lyrics     |
|   List / Chips)   |                                               | - Signal path / DAC |
+-------------------+-----------------------------------------------+---------------------+
| Bottom Playback Bar (Always visible)                                                    |
| [Track Info + Like]           [Transport + Scrubber]             [Volume, Audio Path]   |
+-----------------------------------------------------------------------------------------+
```

### 2.1 Left Sidebar ("Library")
- Resizable width (default ~280px, collapsible to icon-only ~72px).
- Top: Quick navigation (Home, Search).
- Middle: Filter pills (Playlists, Artists, Albums, Downloaded).
- List area: Pinned playlists/favorites at top; sortable by Recents, Alphabetical, Date Added.

### 2.2 Center Main Content
- Dynamic ambient tint: The top 300px extracts the dominant vibrant color from current playlist/album cover with smooth cubic-bezier falloff into true black.
- Sticky sub-header on scroll: When scrolling past the hero artwork, the action bar and track title collapse smoothly into a sticky 60px frosted header.

### 2.3 Right Panel ("Now Playing / Queue / Signal Path")
- Toggleable via bottom bar button or shortcut.
- Displays:
  1. High-resolution album cover with ambient back-glow.
  2. Track title, album name, artist bio summary.
  3. Real-time synced lyrics preview or Signal Path details (hardware DAC, native sample rate, bit depth, bit-perfect status).

---

## 3. Now Playing & Mini-Player UX

### 3.1 Mobile Hero Transition
- Mini-player sits floating 12px above bottom nav bar (liquid glass container).
- Vertical drag up gestures smoothly interpolate the mini-player into full-screen Now Playing:
  - Mini cover art morphs to full-bleed hero square via shared element transition.
  - Controls expand from compact (Play/Next) to full transport (Shuffle, Prev, Play, Next, Repeat, Scrubber, Volume, Device selector).
  - Background blurs with a real-time mesh gradient derived from the artwork.

### 3.2 Scrubbing & Waveform
- Scrubber expands touch target on hover/touch.
- Shows elapsed time on left (`mm:ss`) and remaining/total on right (`-mm:ss`).
- High-precision scrubbing: Dragging down while scrubbing reduces scrub speed (fine scrubbing) for exact sample positioning.

---

## 4. Synced Lyrics Experience (Apple Music / Spotify Best-in-Class)

- **Layout**: Center-aligned or left-aligned with fluid margin.
- **Active line**:
  - Scale up 1.08x.
  - 100% white with subtle glow.
  - Inactive lines dimmed to 30% opacity with progressive Gaussian blur (`sigma: 2.0` on distant lines).
- **Karaoke Word-by-Word**:
  - Gradient mask sweep from left to right as word timestamp progresses.
  - Active syllable highlights with argon cyan / violet shimmer.
- **Interaction**:
  - Tap any lyric line to seek directly to that timestamp.
  - Manual scrolling pauses auto-scroll for 4 seconds, showing a floating "Return to sync" pill button.

---

## 5. Queue Management & Sleep Mode UX

### 5.1 Queue
- Divided into:
  1. Currently Playing
  2. Next Up (User-added queue)
  3. Autoplay / Radio recommendations
- Drag-and-drop handles for reordering with spring animations.
- Swipe-to-dismiss to remove items from queue.

### 5.2 Sleep Mode Shell
- Dedicated minimal night screen:
  - Deep OLED black (`#000000`).
  - Circular countdown timer with argon violet edge.
  - One-tap quick extend buttons (`+5m`, `+15m`).
  - Gradual 45-second exponential volume fade-out before audio stop to prevent sleep interruption.
