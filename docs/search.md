# ArgonMusic Search Pipeline & Relevance Scoring

This document explains how ArgonMusic gathers, normalizes, merges, and ranks search results across **Top Result**, **Songs**, **Albums**, **Artists**, **Playlists**, and **Videos**, and records the before/after accuracy measurements from `tools/search_eval`.

---

## 1. Root Cause of Previous Relevance Failures

1. **Stylised titles were mangled during normalization**:
   - `normalizeTitle` stripped all non-alphanumeric characters to spaces (`"FE!N"` became `"fe n"` in Dart and `"fen"` in Rust).
   - Searching `"fein"` scored `0` on title match for Travis Scott's `"FE!N (feat. Playboi Carti)"`, letting unrelated tracks or covers with literal `"fein"` in the title rank ahead.
2. **`feat.` / `ft.` / `with` credits remained inside normalized titles**:
   - `"Get Lucky (feat. Pharrell Williams and Nile Rodgers)"` did not match `"get lucky"` exactly, allowing karaoke/cover tracks literally titled `"Get Lucky"` to win.
3. **Missing popularity, release-type, and verification signals**:
   - Play counts (`"757M plays"`), view counts (`"283M views"`), release types (`MUSIC_VIDEO_TYPE_ATV` vs `OMV` vs `UGC`), and artist audience/verification were discarded.
   - Cover channels that placed the original artist in parentheses (e.g. `"Unholy (Sam Smith) - Karolina Protsenko"`) falsely won song+artist matches.
4. **Incomplete candidate gathering**:
   - Songs filter alone sometimes misses canonical official releases (e.g. `"pasoori"` returns only 312-play covers in the Songs filter while the 1B-view original sits in unfiltered search and suggestions).
   - Album multi-artist runs (e.g. `"Aashiqui 2"` by `"Jeet Gannguli, Ankit Tiwari & Mithoon"`) were truncated to the first artist run.

---

## 2. Normalization Pipeline (`SearchNormalizer`)

Implemented in [search_normalizer.dart](file:///D:/ArgonMusic/app/lib/domain/search/search_normalizer.dart) (and mirrored for native Rust search in [innertube.rs](file:///D:/ArgonMusic/rust_core/src/innertube.rs)):

1. **Unicode & Diacritic Folding (`foldUnicode`)**:
   - Converts Unicode mathematical styled letters/digits (`U+1D400..U+1D7FF`, e.g. `𝙎𝙡𝙤𝙬𝙚𝙙` → `Slowed`), fullwidth ASCII, curly quotes/dashes, and accented Latin letters (`Señorita` → `Senorita`, `ROSÉ` → `ROSE`).
2. **Featured-Artist & Annotation Stripping (`stripTitleParts`)**:
   - Extracts featured artists from `(feat. X)`, `[ft. X]`, `(with X)`, and inline `feat./ft./featuring X` into `featuredArtists` (kept searchable as artists, removed from the canonical title).
   - Strips variant/quality tags (`Official Video`, `Audio`, `Slowed`, `Remix`, `Karaoke`, `Remaster`, etc.) while **preserving** structural track identifiers like `(Intro)`, `(Outro)`, `(Interlude)`, `(Part 2)`.
   - Tracks non-featured parenthetical tokens (`parenNonFeaturedTokens`) so cover channels putting the original artist in parentheses can be detected and penalized.
3. **Dot-Acronym Collapsing & Plain Form (`normalizePlain`)**:
   - Collapses dot-separated acronyms (`G.O.A.T.` → `goat`, `A.P.T.` → `apt`), removes apostrophes without splitting words, removes remaining punctuation, and collapses whitespace.
4. **Stylised Character Mapping (`normalizeStylisedForms`)**:
   - Generates secondary forms mapping stylised symbols in letter-bearing tokens:
     - `!`, `¡`, `|` → `i` (plus `|`/`1` → `l` alternate form)
     - `0` → `o`, `3`/`€` → `e`, `1` → `i`/`l`, `$`/`5` → `s`, `@`/`4` → `a`, `7`/`+` → `t`
   - Pure numeric tokens (e.g. `295`, `1989`) are preserved untouched.
5. **Bounded Fuzzy Matching**:
   - Optimal String Alignment (Damerau-Levenshtein) and Jaro-Winkler similarity (`boundedFuzzySimilarity`), guarded so tokens shorter than 4 characters never match unrelated short strings.

---

## 3. Multi-Request Candidate Gathering & Caching (`InnerTubeSearchService`)

Implemented in [innertube_search_service.dart](file:///D:/ArgonMusic/app/lib/domain/search/innertube_search_service.dart):

- Fires 7 parallel InnerTube `WEB_REMIX` requests per query:
  1. Unfiltered general search (`search`)
  2. Songs filter (`params: EgWKAQIIAWoMEAMQBBAJEAoQBRAV`)
  3. Videos filter (`params: EgWKAQIQAWoMEAMQBBAJEAoQBRAV`)
  4. Albums filter (`params: EgWKAQIYAWoMEAMQBBAJEAoQBRAV`)
  5. Artists filter (`params: EgWKAQIgAWoMEAMQBBAJEAoQBRAV`)
  6. Playlists filter (`params: EgWKAQIoAWoMEAMQBBAJEAoQBRAV`)
  7. Search suggestions (`music/get_search_suggestions`) — extracting both typed query suggestions and direct entity candidates.
- Merges & deduplicates candidates by ID, keeping the richest metadata across sources (play/view counts, `musicVideoType`, album name, duration, explicit/verified badges, Top Result card flag).
- Extracts `showingResultsForRenderer` / `didYouMeanRenderer` (with local fuzzy fallback in `SearchRelevanceRanker.inferDidYouMean`).
- Caches search results and suggestions in memory for 2 minutes (max 48 search / 80 suggestion entries).
- `SearchScreen` debounces typed suggestions (160 ms) and search queries (300 ms) and cancels stale responses via monotonic request IDs (`_searchRequestId`, `_suggestionRequestId`).

---

## 4. Per-Tab Scoring Model (`SearchRelevanceRanker`)

Implemented in [search_relevance_ranker.dart](file:///D:/ArgonMusic/app/lib/domain/search/search_relevance_ranker.dart):

- **Songs (`scoreTrack`)**:
  - Title match (exact `+1300`, prefix `+920`, word-boundary `+600`, substring `+360`, bounded fuzzy up to `+388`) across both plain and stylised forms.
  - Song + Artist combined match (`+1150`) and token coverage across title, primary artist, and extracted `feat.` artists.
  - Parenthetical cover trap penalty (`-700` if query artist tokens appear only inside non-featured parentheses, not in `artistName`).
  - Release type: `MUSIC_VIDEO_TYPE_ATV` (`+340`) > album track (`+140`) > `OFFICIAL_SOURCE_MUSIC` (`+60`) > `OMV` (`+40`) > `UGC` (`-120`).
  - Log popularity: `log10(plays + 1) * 75`, plus verified artist (`+80`), Top Result card (`+80`), decaying catalog position prior (`max(0, 55 - rank*4)`).
  - Variant penalties (`-720` to `-900`) for karaoke, covers, remixes, slowed/reverb, sped-up, 8D, tribute, acoustic, lyric videos unless requested by the query.
  - Duration sanity (`-420` if `<45s` or `>12m`; `+35` for `90s..480s`).
  - Gentle `SearchUserContext` boost (`+45` liked, `+30` recently played, up to `+50` top artist) without overriding exactness.
- **Videos (`scoreVideo`)**:
  - Prioritizes `OMV` (`+260`) > `OFFICIAL_SOURCE_MUSIC` (`+170`) > `UGC` (`+20`) > `ATV` (`-120`), view count (`log10(views + 1) * 75`), Top Result card (`+180`), and suppresses unofficial covers/parodies unless queried.
- **Artists (`scoreArtist`)**:
  - Exact/prefix/fuzzy name match (`+1500` exact), official `UC...` channel (`+120`), verified (`+140`), `log10(monthlyAudience + 1) * 75`, `- Topic` penalty (`-240`), deduplicated via `deduplicateCanonicalArtists`.
- **Albums (`scoreAlbum`)**:
  - Exact/prefix/fuzzy title match (`+1350` exact; suppresses namesake artist double-count on exact title), multi-artist matching, `Album` (`+220`) > `EP` (`+110`) > `Single` (`+20`) > `Compilation` (`-120`), tribute/karaoke/remix album penalty (`-700`).
- **Top Result (`pickTopResult`)**:
  - Resolves intent across Tracks, Artists, and Albums using query hints (`song`, `by`, `album`, `artist`), song+artist detection, InnerTube Top Result card hint, and verified audience thresholds.

---

## 5. Evaluation Results (`tools/search_eval`)

Measured against recorded live InnerTube snapshots (`golden_set.json`: 55 queries; `heldout_set.json`: 20 queries) and confirmed live with `--live`:

| Dataset & Tab | Baseline Top-1 | Baseline Top-3 | New Top-1 | New Top-3 |
| :--- | :---: | :---: | :---: | :---: |
| **Golden: Songs (38)** | 30/38 (78.9%) | 33/38 (86.8%) | **38/38 (100.0%)** | **38/38 (100.0%)** |
| **Golden: Artists (9)** | 9/9 (100.0%) | 9/9 (100.0%) | **9/9 (100.0%)** | **9/9 (100.0%)** |
| **Golden: Albums (6)** | 4/6 (66.7%) | 6/6 (100.0%) | **6/6 (100.0%)** | **6/6 (100.0%)** |
| **Golden: Videos (2)** | 1/2 (50.0%) | 1/2 (50.0%) | **2/2 (100.0%)** | **2/2 (100.0%)** |
| **Golden: Top Result (52)** | 41/53 (77.4%) | — | **51/52 (98.1%)** | — |
| **Golden Overall (55)** | 44/55 (80.0%) | 49/55 (89.1%) | **55/55 (100.0%)** | **55/55 (100.0%)** |
| **Held-out Overall (20, snapshot)** | 14/20 (70.0%) | 15/20 (75.0%) | **20/20 (100.0%)** | **20/20 (100.0%)** |
| **Held-out Overall (20, LIVE)** | — | — | **20/20 (100.0%)** | **20/20 (100.0%)** |
