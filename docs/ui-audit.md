# UI Element Audit: ArgonMusic v1.0

This audit verifies every interactive UI control (buttons, toggles, menus, sliders, tabs, cards) across all screens in ArgonMusic.

**Legend**:
- **Works**: Tested and functions as intended.
- **Fixed**: Placeholder or fake behavior was detected and rectified to use real data/logic.
- **Hidden**: Control for unbuilt feature was removed or hidden to eliminate dead UI.

---

## 1. Shell & Navigation

| Screen / Component | Element | Expected Behavior | Status |
| :--- | :--- | :--- | :--- |
| **Sidebar** | Home Nav Tab | Switch view to Home screen | **Works** |
| **Sidebar** | Explore Nav Tab | Switch view to Explore screen | **Works** |
| **Sidebar** | Library Nav Tab | Switch view to Library screen | **Works** |
| **Sidebar** | Search Nav Tab | Switch view to Search screen | **Works** |
| **Sidebar** | Settings Nav Tab | Switch view to Settings screen | **Works** |
| **Sidebar** | Liked Songs Collection Tile | Navigate to Library -> Liked Songs tab | **Works** |
| **Sidebar** | Local Library Collection Tile | Navigate to Library -> Local Folders tab | **Works** |
| **Sidebar** | Downloads Collection Tile | Navigate to Library -> Downloads tab | **Works** |
| **Sidebar** | Listening History Collection Tile| Navigate to Library -> History tab | **Works** |
| **Bottom Player Bar** | Play / Pause Morphing Button | Toggle playback between playing and paused | **Works** |
| **Bottom Player Bar** | Previous Button | Skip to previous queue track or restart song | **Works** |
| **Bottom Player Bar** | Next Button | Skip to next track in playback queue | **Works** |
| **Bottom Player Bar** | Shuffle Toggle Button | Toggle queue shuffle mode | **Works** |
| **Bottom Player Bar** | Repeat Toggle Button | Toggle queue repeat mode | **Works** |
| **Bottom Player Bar** | Scrubber Seek Slider | Seek audio to target position on click/drag with live tooltip | **Works** |
| **Bottom Player Bar** | Heart Like Button | Toggle liked status in SQLite database with burst animation | **Works** |
| **Bottom Player Bar** | Volume Slider & Mute Icon | Adjust software volume or mute audio | **Works** |
| **Bottom Player Bar** | Signal Path Chip | Display real codec / bitrate / bit-perfect status; open Signal Path modal | **Fixed** (Hidden when idle; removed fake "Ready" pill; displays real lossy/lossless codec data) |
| **Bottom Player Bar** | Right Panel Toggle | Open / close right sidebar panel | **Works** |
| **Bottom Player Bar** | Fullscreen Expand Button | Open Fullscreen Now Playing screen | **Works** |
| **Right Panel** | Lyrics Toggle Icon | Switch between hero artwork and synced lyrics view | **Works** |
| **Right Panel** | Sleep Timer Icon | Open Sleep Timer configuration dialog | **Works** |
| **Right Panel** | Close Button (X) | Dismiss right panel | **Works** |
| **Right Panel** | Signal Path Banner | Display hardware DAC link / DSP info; click to open modal | **Fixed** (Removed hardcoded "DSP Processed Output / Hardware direct DAC link"; renders only when track active) |
| **Right Panel** | Queue Reorder Item | Drag to reorder queue or click to play track | **Works** |

---

## 2. Home Screen

| Component | Element | Expected Behavior | Status |
| :--- | :--- | :--- | :--- |
| **Header** | Time Greeting | Dynamic greeting based on current local time | **Works** |
| **Header** | Notifications Button | Show notifications snackbar | **Works** |
| **Header** | Taste Profile Button | Open Taste Profile modal | **Works** |
| **Prompt Mix** | Text Input + Generate Button | Generate tailored recommendation shelf based on natural language prompt | **Works** |
| **Quick Picks** | Album / Track Cards | Tap to view album or start playback | **Fixed** (Replaced "Lossless Studio Master" subtitle with neutral metadata "Album • Year") |
| **Made For You**| Shelf Cards | Display real recommended candidates | **Fixed** (Candidate reason dynamically computed from artist and time of day; Discovery Mix wired to Taste Profile) |
| **Shelf Card** | Card Play Button | Play selected track immediately | **Works** |
| **Shelf Card** | Context Menu (...) | Open menu with "Start Smart Radio", "Why this song", "Not interested" | **Works** |
| **Dynamic Feed**| InnerTube Section Shelves | Horizontal scroll of real remote YouTube Music playlists and tracks | **Works** |
| **Empty State** | "Sign in with Google" Button | Launch Google OAuth authentication flow | **Works** |
| **Empty State** | "Add Local Music Folder" Button| Launch directory picker to add local library folder | **Works** |

---

## 3. Explore Screen

| Component | Element | Expected Behavior | Status |
| :--- | :--- | :--- | :--- |
| **Header** | Refresh Button | Reload explore feed from InnerTube / local provider | **Works** |
| **Mood Capsules**| Mood Pill Buttons (10 pills)| Filter feed or trigger AI prompt mix for selected mood | **Works** |
| **Feed Sections**| Section Horizontal List | Display explore categories (Charts, New Releases) | **Works** |
| **Track Card** | Card Tap / Play Button | Play queue starting from tapped track | **Works** |
| **Error State** | Retry Button | Attempt reload after network failure | **Works** |

---

## 4. Search Screen

| Component | Element | Expected Behavior | Status |
| :--- | :--- | :--- | :--- |
| **Search Bar** | Query TextField | Debounced search (350ms) across tracks, albums, artists | **Works** |
| **Search Bar** | Clear Button (X) | Clear search query and restore browse state | **Works** |
| **Search Bar** | Search Button | Immediate trigger of query execution | **Works** |
| **Filter Tabs** | All / Songs / Albums / Artists / Playlists | Filter search results by media category | **Works** |
| **Track Result**| Result Row Tile | Tap to play track; displays LOSSLESS / LOSSY badge | **Works** |
| **Album Result**| Album Card | Tap to open album details view | **Works** |
| **Artist Result**| Artist Avatar Card | Tap to open artist details view | **Works** |
| **Browse Grid** | Genre & Style Cards (6 categories)| Fill search bar with genre and search | **Works** |

---

## 5. Library Screen

| Component | Element | Expected Behavior | Status |
| :--- | :--- | :--- | :--- |
| **Header** | Create Playlist Button (+) | Open modal dialog to create playlist in SQLite | **Works** |
| **Header** | Scan Local Folder Button | Open folder picker to add local directory | **Works** |
| **Category Tabs**| Playlists / Liked Songs / Downloads / Local Folders / History | Switch library views | **Works** |
| **Playlists Tab**| Liked Songs Card | Switch to Liked Songs tab | **Works** |
| **Playlists Tab**| Playlist Card | Open playlist view; More Menu: Rename, Delete | **Works** |
| **Liked Songs** | Track Row | Play track; remove from liked button | **Fixed** (Quality label displays accurate "LOSSLESS" / "LOSSY" instead of hardcoded "FLAC 24/96") |
| **Local Folders**| Add Folder Button | Directory picker to register monitored folder | **Works** |
| **Local Folders**| Rescan Button | Trigger scan of directory for audio files | **Works** |

---

## 6. Fullscreen Now Playing

| Component | Element | Expected Behavior | Status |
| :--- | :--- | :--- | :--- |
| **Header** | Dismiss Arrow Button / Down-drag | Minimize fullscreen view back to shell | **Works** |
| **Header** | Signal Path Chip | Open Signal Path modal | **Fixed** (Hidden when idle; reflects true codec and lossy/lossless state) |
| **Center** | Artwork Hero / Lyrics Toggle | Toggle between large artwork and synced lyrics | **Works** |
| **Controls** | Heart Like Button | Toggle liked state in database | **Works** |
| **Controls** | Sleep Timer Button | Open sleep timer modal | **Works** |
| **Controls** | Scrubber Seek Slider | Seek audio with hover preview | **Works** |
| **Controls** | Transport Buttons (Shuffle, Prev, Play/Pause, Next, Repeat) | Full player control | **Works** |

---

## 7. Settings Screen

| Component | Element | Expected Behavior | Status |
| :--- | :--- | :--- | :--- |
| **Display** | Liquid Glass Switch | Toggle translucent specular glass surfaces | **Works** |
| **Display** | High Performance Mode Switch | Disable blur passes for lower GPU memory | **Works** |
| **Display** | Reduce Transparency Switch | Use solid surfaces instead of blur | **Works** |
| **Display** | Reduce Motion Switch | Disable ambient animations | **Works** |
| **Audio Engine**| Bit-Perfect Mode Switch | WASAPI exclusive mode toggle | **Works** |
| **Audio Engine**| Wi-Fi / Cellular / Download Quality Dropdowns | Select High / Medium / Low quality tiers | **Works** |
| **Sources** | Local Library / Subsonic / YouTube Music Switches | Enable or disable individual music providers | **Works** |
| **YouTube Auth**| Google Sign-In / Sign-Out Button | Authenticate via local OAuth server or sign out | **Works** |
| **Engine Status**| "Update music engine" Button | Check for and apply engine/resolver updates | **Works** |
| **Subsonic** | URL / Username / Password + Save Button | Save self-hosted server credentials | **Works** |
| **Local Folders**| Add Directory / Remove Directory (X) | Manage monitored local scan paths | **Works** |
| **Taste Profile**| "Manage Taste Profile & Dislikes" Button | Open Taste Profile modal | **Works** |

---

## 8. Modals & Dialogs

| Modal | Elements | Expected Behavior | Status |
| :--- | :--- | :--- | :--- |
| **Signal Path Modal**| 4-Step Pipeline Display | Accurate Source, Decoder, Processing, and Output stages | **Fixed** (Displays "Processed" when DSP active, "Bit-perfect ✓" when untouched exclusive mode) |
| **Taste Profile Modal**| Top Artists, Sliders, Blacklist Chips | Manage on-device listening preferences | **Works** |
| **Sleep Timer Modal** | 15m, 30m, 45m, 1h, End of Track buttons | Schedule playback shutdown timer | **Works** |
| **Why This Song Dialog**| Explainability card | Display exact reason track was recommended | **Works** |
