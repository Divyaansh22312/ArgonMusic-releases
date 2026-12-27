# ArgonMusic AI Recommender Architecture & Design

## 1. Overview & Objectives

The ArgonMusic recommendation system is designed to provide Spotify-quality personalized music discovery while operating with high efficiency on desktop and mobile clients. It combines:
1. **Multi-Source Candidate Generation**: Harvesting candidates from YouTube Music's related graph (`ytmusicapi` / InnerTube), Subsonic / OpenSubsonic artist similarity, and local offline library metadata.
2. **On-Device Event Logging & Signal Collection**: An SQLite-backed store logging play starts, skips, completions, dwell times, and likes.
3. **Hybrid Content & Behavioral Scoring**: Lightweight on-device scoring that balances user affinity, provider quality, recency decay, and explicit blacklist penalties.
4. **Maximal Marginal Relevance (MMR) Diversification**: Eliminating monotonic loops of identical artists, providing balanced variety across genres and eras.
5. **Zero-Crash Offline Resiliency**: Seamless fallback to local and seed-based candidates when network providers are offline.
6. **Transparent Explainability & Control**: User-facing "Why this song?" attributions and one-tap "Not interested" actions that immediately update the ranking weights.

---

## 2. Recommender Pipeline Architecture

```
[ Listening Activity & User Feedback ]
  │  ├─ Play Starts (t=0)
  │  ├─ Dwell Time & Scrubbing (seconds)
  │  ├─ Skips (< 30s or < 50% = skip, > 50% = partial listen)
  │  ├─ Completions (fraction >= 0.90)
  │  ├─ Likes (positive reinforcement)
  │  └─ "Not Interested" (hard negative blacklist)
  ▼
[ Local SQLite Event Store (ListeningHistoryDao) ]
  │
  ▼
[ Signal Aggregator & User Taste Profile ]
  │  ├─ Top Artists & Genres (decayed by recency)
  │  ├─ Affinity Weights (likes = +5, complete = +3, skip = -4, dislike = -∞)
  │  └─ Time-of-day listening context (Morning, Afternoon, Evening, Night)
  ▼
[ Candidate Generation Pool ]
  ├─ YouTube Music Related Graph (/related/{track_id})
  ├─ Subsonic / OpenSubsonic Similar Songs (getSimilarSongs)
  ├─ Local Library Tag & Genre Neighbors (matching artist/album/genre)
  └─ Editorial Seeds & Curated Mixes
  ▼
[ Deduplication & Blacklist Filtering ]
  │  ├─ Filter out disliked tracks and blacklisted artists
  │  └─ Deduplicate identical (title, artist) pairs across providers
  ▼
[ On-Device Scoring & Ranking Engine ]
  │  Score = w_artist * ArtistAffinity + w_genre * GenreAffinity
  │        + w_recency * RecencyDecay + w_lossless * QualityBonus
  │        - w_fatigue * RecentPlayPenalty
  ▼
[ Maximal Marginal Relevance (MMR) Diversification ]
  │  Select next item maximizing: λ * Score(i) - (1 - λ) * max(Sim(i, selected))
  ▼
[ Presentation Surfaces ]
  ├─ Home Feed: "Made for You", "Daily Mix 1-3", "Time of Day Mix"
  ├─ Smart Radio: "Start Track Radio", "Start Artist Radio"
  ├─ Natural Language Prompt Mix: e.g. "chill lo-fi", "energetic synthwave"
  └─ Up Next / Sleep Auto-Queue
```

---

## 3. Signal Collection & Weighting Schema

Listening events are classified into explicit and implicit behavioral signals:

| Signal Type | Trigger Condition | Weight Effect | Interpretation |
|---|---|---|---|
| **Like / Heart** | User clicks heart | `+5.0` | Explicit high positive preference |
| **Full Completion** | Playback reaches $\ge 90\%$ duration | `+3.0` | High implicit engagement |
| **Extended Dwell** | Playback between $50\%$ and $90\%$ | `+1.5` | Moderate positive interest |
| **Early Skip** | User skips before $30\text{s}$ or $< 50\%$ | `-4.0` | Negative signal / disinterest |
| **Rapid Skip** | User skips within $< 5\text{s}$ | `-6.0` | Strong immediate rejection |
| **Dislike / "Not Interested"** | User taps "Not interested" | $-\infty$ | Hard negative (suppressed from recommendations) |
| **Recent Repetition** | Played within last 2 hours | `-2.5` | Fatigue suppression penalty |

### Recency Decay
Affinity scores decay exponentially over time to adapt to evolving musical tastes:
$$\text{Weight}(t) = \text{BaseWeight} \times e^{-\lambda \cdot \Delta t}$$
where $\Delta t$ is the age in days and $\lambda = 0.05$ (half-life of ~14 days).

---

## 4. Candidate Generation Strategies

1. **Track Radio / Seed Graph**:
   - Queries `http://127.0.0.1:8765/related/{track_id}` for YouTube Music tracks.
   - Maps Subsonic `getSimilarSongs` for Subsonic library collections.
   - Retrieves matching tracks from local SQLite library sharing artist, composer, or album tags.
2. **Daily Mix Clustering**:
   - Groups top listened artists into 2–3 acoustic clusters (e.g. Electronic/Ambient, Rock/Alternative, Acoustic/Pop).
   - Generates mixed seed candidate lists pairing familiar favorites (60%) with fresh discoveries (40%).
3. **Time of Day Adaptation**:
   - **Morning (05:00 - 11:59)**: Upbeat, acoustic, energetic, morning coffee vibes.
   - **Afternoon (12:00 - 17:59)**: Focus, productivity, pop, electronic flow.
   - **Evening (18:00 - 22:59)**: Chill, melodic, unwinding, indie.
   - **Late Night (23:00 - 04:59)**: Ambient, lo-fi, sleep, downtempo.

---

## 5. Diversity & Maximal Marginal Relevance (MMR)

To prevent the common recommender trap of recommending 10 songs by the exact same artist or album, candidates pass through an MMR selection phase:
$$\text{MMR} = \operatorname{argmax}_{d_i \in C \setminus S} \left[ \lambda \cdot \text{Score}(d_i) - (1 - \lambda) \max_{d_j \in S} \operatorname{Sim}(d_i, d_j) \right]$$
- $\lambda \in [0.65, 0.75]$ balances relevance and diversity.
- $\operatorname{Sim}(d_i, d_j) = 1.0$ if same artist, $0.5$ if same genre/album, $0.0$ otherwise.
- Hard constraint: maximum 2 tracks per artist in any 15-track shelf.

---

## 6. Explainability & User Attribution

Every recommended track carries an explainability label visible in the UI:
- *"Because you listened to [Artist]"*
- *"Your most played this week"*
- *"Similar to [Track Name]"*
- *"Perfect for your evening focus"*
- *"Rediscovered favorite"*
