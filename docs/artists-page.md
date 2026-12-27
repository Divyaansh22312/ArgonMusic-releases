# Artist Page Parity & Cross-Platform Alignment (Windows & Android)

## Overview & Background

In previous versions, navigation to an Artist Page functioned on Android devices but exhibited severe visual, structural, and behavioral degradation on Windows desktop builds.

This document details the root causes identified, the architectural parity established across Android and Windows, the parser determinism verified via recorded fixture (`test/fixtures/artist_page.json`), and the responsive adaptations supporting both desktop workstations ($\ge 640$px) and mobile devices ($< 640$px).

---

## 1. Root Causes of Windows Breakages

1. **Artist Channel Resolution from Search Queries**:
   - When navigating from the bottom player bar or search results, artists are frequently opened with `Artist(id: '', name: 'Artist Name')` without a known channel ID.
   - YouTube Music's InnerTube API returns exact artist matches inside `musicCardShelfRenderer` at the top of the search payload. The parser previously only scanned `itemSectionRenderer`, skipping the card shelf entirely.
   - On Windows desktop, this caused search resolution to either pick the wrong artist (e.g. resolving Sabrina Carpenter for Taylor Swift) or fail completely and return `null`, rendering a blank screen.

2. **Empty Desktop Album Table Column**:
   - The desktop layout for Popular Songs renders four columns: `#`, `Title & Artist`, `Album`, and `Duration`.
   - The artist browse parser previously set `albumName: ''` across all popular songs, leaving the third column perpetually empty on Windows.

3. **Horizontal Shelf Chevron Button Stalling**:
   - On Windows desktop, `ArgonScrollableShelf` provides left and right chevron arrow buttons on hover to scroll cards horizontally.
   - `_updateBounds()` was previously only invoked in `didUpdateWidget` if `oldWidget.controller != widget.controller`. Because the controller was internal (`null`), asynchronous data loading never triggered `_updateBounds()`, leaving `_canScrollRight = false` and hiding the right chevron on hover.

4. **Inoperative "Show all" Buttons**:
   - All shelf header buttons ("Show all") had empty lambda stubs (`onShowAll: () {}`). Users clicking "Show all" on Albums or Singles & EPs experienced zero response.

5. **Missing Fallback Bio & Audience Shelf**:
   - Modern InnerTube responses frequently place artist biographies and monthly listener counts inside `musicDescriptionShelfRenderer` (Section 8) rather than the top immersive header. These fields were previously ignored.

6. **Low-Resolution Avatars**:
   - Avatars extracted from thumbnail arrays were constrained to 120-250px variants, appearing blurry on high-DPI desktop screens (1080p, 1440p, 4K).

---

## 2. Cross-Platform Parity Architecture

### Parser Parity (`YouTubeMusicProvider.parseArtistBrowseData`)
The parser is now deterministic and decoupled from network layers, allowing identical parsing on Windows, Android, and test suites:
- **InnerTube Layout Handling**: Supports both `singleColumnBrowseResultsRenderer` (Android/mobile) and `twoColumnBrowseResultsRenderer` (Windows/desktop).
- **Exact Match Channel Search**: Searches `musicCardShelfRenderer` first, then validates exact title matches in `itemSectionRenderer`.
- **Album Extraction in Songs**: Inspects `flexColumns` for endpoints containing `MPREb_` browse IDs or `MUSIC_PAGE_TYPE_ALBUM` page types, populating `Track.albumName`.
- **Bio & Listener Extraction**: Pulls from `musicDescriptionShelfRenderer` if missing in the primary header.
- **Ultra-Sharp HD Cover Variants**: All avatars and covers are transformed through `ArtworkUtils.getHighResUrl(..., targetSize: 1200)` using `=w1200-h1200-l90-rj` query parameters.

### Full Discography Subpage (`_buildShowAllView` & `getArtistDiscography`)
- Clicking "Show all" on Albums or Singles & EPs triggers `_openShowAll(...)`.
- Calls `YouTubeMusicProvider.getArtistDiscography(browseId, params)` to fetch the comprehensive discography directly from InnerTube.
- Renders a responsive grid (`_buildGridShelf`) with 2 to 6 columns depending on window width ($<480\text{px}: 2$, $<720\text{px}: 3$, $<980\text{px}: 4$, $<1280\text{px}: 5$, $\ge 1280\text{px}: 6$).
- Integrated with `PopScope` to handle system back navigation (Android back gesture, Windows back button, Esc key).

### Desktop vs Mobile Layout Parity
| Component | Desktop ($\ge 640$px) | Mobile ($< 640$px) |
| :--- | :--- | :--- |
| **Hero Avatar** | 160x160 circular HD with accent glow | 72x72 circular HD with accent glow |
| **Typography** | 32pt bold artist title | 22pt bold artist title |
| **Action Buttons** | Wrapped row (Follow, Play, Shuffle, Artist Radio) | Horizontally scrollable row with zero vertical overflow |
| **Popular Songs** | 4-column data table (`#`, Title, Album, Time) | 2-line list tile (Title, Artist, Duration) |
| **Shelves** | `ArgonScrollableShelf` with hover chevrons | Touch scroll with momentum physics |
| **Shelf Height** | Generous 245px (Albums/Singles) & 240px (Playlists) | 245px (Albums/Singles) & 240px (Playlists) |
| **Show All Grid** | 3 to 6 columns responsive grid | 2 columns responsive grid |

---

## 3. Verification & Test Evidence

### Parser & Widget Tests (`app/test/part5_artist_page_test.dart`)
1. **Fixture Parser Test**:
   - Verified against `test/fixtures/artist_page.json` (Arijit Singh).
   - Validates name, 1200px avatar rewrite, bio, monthly audience, 10 popular songs with album names, 10 albums, 10 singles, and 10 related artists.
2. **Desktop Windows Layout Test (1280x800)**:
   - Validates hero header, audience count, action buttons (Follow, Play, Shuffle, Artist Radio).
   - Validates Follow toggle backed by SQLite database (`isArtistFollowed`).
   - Validates Popular songs table with non-empty Album column.
   - Validates horizontal shelves for Albums, Singles & EPs, Fans also like.
   - Captures screenshot: `docs/screenshots/part5_artist_page_desktop.png`.
3. **Desktop Show All Discography Subpage Test**:
   - Opens "Show all" discography view.
   - Verifies header format `${artist.name} — Albums` and item count.
   - Verifies responsive grid rendering.
   - Verifies back navigation restores main artist page.
   - Captures screenshot: `docs/screenshots/part5_artist_show_all_desktop.png`.
4. **Mobile Android Layout Test (360x640)**:
   - Validates compact stacked hero, avatar, action buttons, and touch-based shelves.
   - Verifies zero layout overflow.
   - Captures screenshot: `docs/screenshots/part5_artist_page_mobile.png`.
5. **Empty & Error State Fallbacks**:
   - Validates graceful rendering when sections are empty without crashing.
6. **ArgonScrollableShelf Chevron Navigation**:
   - Validates scroll metrics listener and post-frame layout updates on desktop.

### Generated Screenshots
- [part5_artist_page_desktop.png](file:///D:/ArgonMusic/docs/screenshots/part5_artist_page_desktop.png)
- [part5_artist_show_all_desktop.png](file:///D:/ArgonMusic/docs/screenshots/part5_artist_show_all_desktop.png)
- [part5_artist_page_mobile.png](file:///D:/ArgonMusic/docs/screenshots/part5_artist_page_mobile.png)
