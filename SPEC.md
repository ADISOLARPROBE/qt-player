# Android Music Player (Flutter) — Master Product & Engineering Specification (`SPEC.md`)

> **Anti-AI-Slop Mandate**: Zero generic Material 3 defaults, zero unstyled standard AppBars, zero muddy neon gradients, and zero cookie-cutter cards. Every screen, pixel measurement, typography pairing, glass blur, micro-interaction, and audio pipeline follows the curated visual references in `ui refrance/` and the battle-tested engine architecture of `aarush-io/melo`.

---

## 1. Visual Design System & Reference Mapping (`ui refrance/`)

Every screen in the application is directly anchored to specific visual patterns across the 9 reference boards in `ui refrance/`:

| Reference File | Core Visual & UX Pattern Adopted |
| :--- | :--- |
| **`cf838086a48d34d4ba6d66850208b52d.jpg`** & **`fee4296f057a5d5b17bd5ca60dba08a5 (1).jpg`** | **Primary Tri-Screen Blueprint**:<br>1. **Home Screen (Left)**: Top-left soft pink/violet radial spotlight, avatar + circular Search/Heart buttons, `"Hi, Samantha"` display greeting, `#C8E05B` lime active pill (`All`), pastel lavender (`#D5A8F8`) `"Discover weekly"` hero card with cutout portrait & deep plum (`#3A125E`) play button, `"Top daily playlists"` rows, and the 5-icon frosted glass floating bottom dock with `#C8E05B` active circle.<br>2. **Now Playing Screen (Center)**: Warm beige/amber top-half atmospheric blur sampled from the artwork, **large circular vinyl/portrait artwork (`260×260 dp`)**, centered track title (`Starlit Reverie`) & artist (`Budiarti x Lil magrib`), **3-line faded inline lyrics preview** (center line crisp `#FFFFFF`, top/bottom lines faded at 35% opacity), `#C8E05B` lime seek bar with glowing thumb & timestamps (`0:28` / `-2:15`), and transport bar (`Shuffle`, dark circle `Prev`, `#C8E05B` lime circle `Play/Pause`, dark circle `Next`, `Lyrics/Queue` icon).<br>3. **My Music Screen (Right)**: Minimal top bar (`←`, `My Music`, `⋯`), filter chips (`All` in `#C8E05B` lime, `Playlists`, `Liked Songs`, `Downloaded`), clean vertical playlist/song list with `16dp` rounded cover art + right circular play buttons, and a **compact floating glass dual-action pill (`⏭ | 🔀`)** hovering at the bottom center. |
| **`07534eb38d9a53ff4aa0b90206a39b04.jpg`** (*Muzira*) | **Artist Grid & Story/Friend Row**:<br>• 2-column circular **Artists** portrait grid (`Alicia Keys`, `Sam Smith`) with colorful studio backdrop circles under `Songs | Albums | Artists` segmented pills.<br>• Horizontal circular **"Listening Now / Jam Friends" row** (`+ You`, `Mary`, `Penny`, `John`) on the Discover/Jam header.<br>• 2-column square mood cards (`Made for you`: `Road`, `Love`) with bold bottom-left labels. |
| **`1c21aa9d796b831d07913a2ede272a7b.jpg`** (*Kurate*) | **Editorial Track Breakdown & Expandable Metadata**:<br>• Top multi-bar audio spectrum visualizer header.<br>• Expandable track row (`Info ↑ / ↓`) that reveals inline editorial credits (`Artist(s)`, `Genre: Ambient, Easy Listening`) without leaving the list.<br>• Sleek edge-to-edge bottom mini-player sheet with track thumbnail, title, and compact transport row. |
| **`725328c3226cce4e1bee278ebea50ffb.jpg`** | **Warm Glass Library Cards & Mood Tag Cloud**:<br>• Top segmented pill switcher (`Created | Liked`) + sort pill (`Newest ∨`) + circular search button.<br>• 2-column frosted glass showcase cards with inset rounded artwork and micro-pill action counters (`❤️ 23`, `▶`, `💬 23`).<br>• Stacked Tilted Vinyl/Cover preview with an organic cluster of glass genre/mood pills (`Synthwave`, `Lo-fi`, `Ambient`, `Drill`, `Neo-soul`). |
| **`1ed30bb1cffb52343be5bccddcd0a573.jpg`** | **Floating Pill Mini-Player & Tactile Bottom Controls**:<br>• Ultra-clean floating pill mini-player (`borderRadius: 36dp`) with left white circular Play/Pause button, middle title + thin gold/lime progress bar, and right rounded-square cover thumbnail.<br>• Bottom 5-icon utility bar (`Brightness/Theme`, `Queue`, `Cast/Jam`, `Bookmark`, `More`). |
| **`480179846cdc9612bfa418471aac0e3d.jpg`** | **Jamming Party Live Chat & Stream Overlay**:<br>• Live scrolling participant chat list (avatar + username + message) with a frosted bottom pill message input bar (`Message...`) and circular send button, used directly inside our **Jamming Party** room drawer. |
| **`d38c4e82288b798c0029e4cc1e4ceab9.jpg`** | **Full-Bleed Hero Detail Header & 3D Stacked Carousel**:<br>• 3D perspective stacked cover carousel with pagination dots for Featured Playlists/Albums.<br>• Full-bleed artist/album hero header that fades smoothly into the dark `#0D0C14` surface with inline genre tags and a prominent primary action pill. |
| **`f34b66dca4b01ceb42908e30050fa990.jpg`** | **Fanned Card Stack & Radial Wheel Dial**:<br>• Fanned 3-card deck (`Transform.rotate` + offset cards peeking from the left) for `"I'm Feeling Lucky"` / Quick Mix discovery.<br>• **Radial Arc / Wheel Selector** at the bottom of the sheet—used for our **Sleep Timer & Equalizer Preamp Dial** instead of boring dropdowns. |

---

## 2. Strict Color, Typography & Geometry Tokens

### 2.1 Color System (`AppColors`)
| Token Name | Hex Value | Purpose |
| :--- | :--- | :--- |
| `bgObsidian` | `#0D0C14` | Primary app background canvas |
| `bgPureBlack` | `#000000` | Optional AMOLED pure black mode (ported from Melo) |
| `surfacePill` | `#1C1B24` | Inactive filter chips, circular icon buttons, track row play circles |
| `surfaceGlass` | `#24232E` @ `68%` | Floating bottom navigation dock, compact `⏭ | 🔀` pill, mini-player (with `BackdropFilter` sigma `24`) |
| `glassStroke` | `#FFFFFF` @ `10%` | `1px` specular top/outer border on all glass pills and cards |
| `accentLime` | `#C8E05B` | Primary brand accent: active chip (`All`), active nav circle, Now Playing play/pause circle, seek bar active track |
| `accentLavender` | `#D5A8F8` | Curated hero card surface (`Discover weekly`), secondary badge highlight |
| `accentDeepPlum` | `#3A125E` | Play button fill inside the Lavender hero card |
| `accentCoral` | `#F48FB1` | Secondary hero card & live Jam badge accent |
| `accentMint` | `#8FE3BC` | Melo signature lossless / high-res stream indicator badge |
| `textPrimary` | `#FAFAFA` | Primary headings, active lyric line, track titles |
| `textSecondary` | `#9A98A6` | Artist subtitles, song counts (`By Budiarti • 8 Songs`), inactive chip labels |
| `textMuted` | `#565463` | Faded adjacent lyric lines on Now Playing (`35%` effective contrast), timestamps |
| `textOnAccent` | `#111017` | Dark ink used on `#C8E05B` lime and `#D5A8F8` lavender surfaces |

### 2.2 Typography Scale (No Generic Roboto Defaults)
- **Primary Display & UI Font**: `Plus Jakarta Sans` (Weights: `500 Medium`, `600 SemiBold`, `700 Bold`)
- **Editorial / Monospace Accent Font**: `JetBrains Mono` / `Doto` (for bitrates `24-bit / 96kHz FLAC`, room codes `JAM-842`, and timestamps `0:28`)
- **Scale**:
  - **Greeting Header (`Hi, Samantha`)**: `28sp`, `700 Bold`, letter-spacing `-0.6px`
  - **Section Header (`Curated & trending`, `Top daily playlists`)**: `20sp`, `600 SemiBold`, letter-spacing `-0.4px`
  - **Now Playing Title (`Starlit Reverie`)**: `24sp`, `700 Bold`, centered
  - **Active Lyric Line**: `18sp`, `600 SemiBold`, `#FAFAFA` (adjacent lines `15sp`, `400 Regular`, `#565463`)
  - **Track Row Title**: `15.5sp`, `600 SemiBold`, `#FAFAFA`
  - **Track Row Subtitle**: `13sp`, `400 Regular`, `#9A98A6`
  - **Filter Pill Label**: `13.5sp`, `600 SemiBold`

### 2.3 Component Geometry & Spacing
- **Page Horizontal Gutter**: `20dp`
- **Section Vertical Rhythm**: `26dp`
- **Filter Chip Pill**: Height `40dp`, horizontal padding `20dp`, `borderRadius: 999dp` (full stadium)
- **Curated Hero Card**: Height `188dp`, `borderRadius: 28dp`, internal padding `22dp`, right-aligned cutout portrait artwork overlapping the right edge
- **Playlist / Track List Row**: Cover art `56×56 dp` with `borderRadius: 16dp`; right circular play button `38×38 dp` (`#1C1B24` surface with `#FAFAFA` play triangle)
- **Floating Glass Bottom Nav Dock**: Height `72dp`, horizontal margin `20dp`, bottom margin `20dp`, `borderRadius: 36dp`, 5 evenly spaced icons; active icon sits inside a `48×48 dp` `#C8E05B` lime circle
- **Compact Floating Dual-Action Pill (`My Music` screen)**: Width `112dp`, height `48dp`, `borderRadius: 24dp`, frosted glass with vertical `1px` center divider between `Next Track (⏭)` and `Shuffle All (🔀)`

---

## 3. Core Technical Architecture (Ported from `aarush-io/melo`)

```mermaid
flowchart TD
    subgraph UI["Presentation Layer (Custom Flutter Design System — Zero Default M3 Chrome)"]
        Home["Home Screen ('Hi, Samantha', Chips, Lavender/Lime Hero Carousel, Top Daily Playlists)"]
        NowPlaying["Now Playing (Circular 260dp Art, Warm Top Blur, 3-Line Inline Lyrics, Lime Seek & Transport)"]
        MyMusic["My Music & Library (Filter Pills, Expandable Credits Row, Floating ⏭|🔀 Glass Pill)"]
        JamParty["Jamming Party Hub (Avatar Story Row, Room Code/QR, Shared Upvote Queue, Live Chat Overlay)"]
        Sheets["Tactile Modals (Full Word-by-Word Lyrics, 10-Band EQ + Radial Wheel Sleep Timer)"]
    end

    subgraph State["State & Audio Pipeline Controllers (flutter_riverpod)"]
        PlayerCtrl["MeloPlayerController (Queue, Persistent Shuffle, Crossfade, Preloader, Sleep Timer)"]
        CatalogCtrl["CatalogController (YTM InnerTube, TrackMatcher, Lossless Add-ons, Local Files)"]
        LyricsCtrl["LyricsController (Word-by-Word TTML & Synced LRC Engine)"]
        CanvasCtrl["CanvasController (Apple/Spotify/Tidal Looping Motion Cover Lookup)"]
        JamCtrl["JamPartyController (Clock Drift Compensation, Local Wi-Fi WS Server & Cloud Relay)"]
    end

    subgraph Engine["Infrastructure & Protocols (Ported from aarush-io/melo)"]
        InnerTube["YouTubeClients Cascade (VISIONOS → ANDROID_VR → ANDROID → TVHTML5 → IOS → MWEB → WEB)"]
        AddonEngine["AddonResolver (JioSaavn 320kbps / Lossless FLAC Stream Upgrade + Instant YTM Fallback)"]
        LyricsEngine["6-Provider Lyrics Cascade (lrc.red TTML → BetterLyrics → LyricsPlus → Unison → LRCLIB → KuGou)"]
        AudioFX["just_audio + audio_service + Android 10-Band Equalizer, BassBoost, Virtualizer & Loudness"]
        JamTransport["shelf_web_socket Local Hotspot Server (<20ms P2P) + Internet WebSocket Room Relay"]
        DiscordRPC["Kizzy-Style Discord Rich Presence Gateway"]
    end

    UI --> State
    PlayerCtrl --> AudioFX
    CatalogCtrl --> InnerTube
    CatalogCtrl --> AddonEngine
    LyricsCtrl --> LyricsEngine
    JamCtrl --> JamTransport
    PlayerCtrl --> DiscordRPC
```

---

## 4. Screen-by-Screen Functional Specification

### 4.1 Screen 1 — Home & Discovery (`HomeScreen`)
- **Atmospheric Canvas**: `#0D0C14` background with a soft radial top-left mesh glow (`#F869D5` → `#6B2CF5` at `28%` opacity, `sigma: 60`).
- **Top Header Bar**:
  - Left: `44×44 dp` circular user avatar with subtle `1px` glass border (tapping opens profile/name editor & stats).
  - Right: Two `44×44 dp` circular `#1C1B24` buttons for **Unified Search** (`🔍`) and **Liked Songs** (`♡`).
- **Greeting & Category Chips**:
  - Bold `"Hi, Samantha"` greeting.
  - Horizontal pill bar: `All` (active `#C8E05B` lime fill, `#111017` text), `New Release`, `Trending`, `Top Charts`, `Speed Dial`, `Ambient`.
- **Curated & Trending Section**:
  - Horizontal snapping carousel (with optional fanned-card stack toggle inspired by `f34b66dca4b01ceb42908e30050fa990.jpg`).
  - Card 1 (`Discover weekly`): `#D5A8F8` lavender surface, title, 2-line description, `48×48 dp` `#3A125E` deep plum play button, inline `♡`, `⬇` (offline cache), `⋯` buttons, and right-aligned high-contrast portrait art.
  - Card 2 (`I'm Feeling Lucky` / `Release Radar`): `#C8E05B` lime surface peeking from the right edge (`16dp` peek width).
- **Top Daily Playlists & Speed Dial**:
  - Section header `"Top daily playlists"` with `"See all"` button.
  - Vertical list of tracks/playlists (`Starlit Reverie`, `Midnight Confessions`, `Lost in the Echo`) with `56×56 dp` `16dp`-radius artwork, title, `"By Artist • N Songs"`, and a `38×38 dp` circular play button.

### 4.2 Screen 2 — Full Now Playing (`NowPlayingScreen`)
- **Exact Layout from `cf838086a48d34d4ba6d66850208b52d.jpg` (Center Phone)**:
  - **Top Atmospheric Bleed**: The top 55% of the screen renders a soft, diffused radial gradient extracted from the current track's cover art (`ArtworkPalette`), fading smoothly into `#0D0C14` obsidian over the bottom 45%.
  - **Top Bar**: `42×42 dp` frosted circular Back/Collapse button (`←`), centered `"Now Playing"` title (`16sp`, `600 SemiBold`), and `42×42 dp` frosted circular Heart/Favorite button (`♡`).
  - **Circular Hero Artwork (`260×260 dp`)**:
    - Framed in a crisp circular mask with subtle ambient drop shadow.
    - Supports optional slow vinyl rotation or **Melo Looping Canvas video** inside the circle (or full-bleed toggle).
  - **Track Title & Artist**:
    - Centered `24sp` bold title (`Starlit Reverie`) and `14sp` muted artist subtitle (`Budiarti x Lil magrib`).
  - **3-Line Inline Synced Lyrics Preview**:
    - Directly below the artist subtitle, displays 3 synced lines at all times:
      - *Previous line* (`14sp`, `30%` opacity, top fade)
      - *Current active line* (`16.5sp`, `600 SemiBold`, `#FAFAFA`, word-by-word glow if TTML available)
      - *Next line* (`14sp`, `30%` opacity, bottom fade)
    - Tapping the 3-line preview expands the **Full-Screen Word-by-Word Karaoke Lyrics Sheet** (with shareable lyrics card generator).
  - **Lime Seek Bar & Timestamps**:
    - Active track in `#C8E05B` lime (`3dp` height), glowing `#C8E05B` circular thumb (`14dp`), inactive track in `#2A2935`, with `0:28` left and `-2:15` remaining right timestamps.
  - **Bottom Transport Row**:
    - `Shuffle` (`🔀`), `48×48 dp` dark translucent circle `Previous` (`⏮`), `64×64 dp` `#C8E05B` lime circle `Play/Pause` (`⏸` in dark `#111017`), `48×48 dp` dark translucent circle `Next` (`⏭`), and `Queue / Lyrics / EQ` drawer button.

### 4.3 Screen 3 — My Music & Unified Library (`MyMusicScreen`)
- **Exact Layout from `cf838086a48d34d4ba6d66850208b52d.jpg` (Right Phone) + `07534eb38d9a53ff4aa0b90206a39b04.jpg` + `1c21aa9d796b831d07913a2ede272a7b.jpg`**:
  - **Header**: Circular back/menu button, centered `"My Music"` title, circular `⋯` options button (sort, import playlist CSV/Spotify link, scan local files).
  - **Filter Chips**: `All` (`#C8E05B` lime), `Playlists`, `Liked Songs`, `Downloaded`, `Artists` (switches to the 2-column circular artist grid from *Muzira*), `Local Files`.
  - **Expandable Track/Playlist Rows**:
    - Standard view matches `cf838086a48d34d4ba6d66850208b52d.jpg` (`56×56 dp` rounded cover, title, `"By Author • 24 Songs"`, right circular play button).
    - Long-press or tapping `Info ↓` expands the inline editorial credit block from *Kurate* (`1c21aa9d796b831d07913a2ede272a7b.jpg`) showing audio format (`24-bit FLAC / 320kbps AAC`), source (`YouTube Music / Add-on / Local`), album, and genre tags.
  - **Floating Dual-Action Glass Pill (`⏭ | 🔀`)**:
    - Hovering centered near the bottom (`bottom: 28dp` when inside sub-screen or above nav), offering instant one-thumb **Skip / Quick Play** and **Shuffle Library**.

### 4.4 Screen 4 — Jamming Party Hub ("Listen Together" — 3rd Bottom Nav Tab)
- **Visual Inspiration**: Combines the horizontal circular friend row from *Muzira* (`07534eb38d9a53ff4aa0b90206a39b04.jpg` — `+ You`, `Mary`, `Penny`, `John`) with the dark glass live chat & stream cards from `480179846cdc9612bfa418471aac0e3d.jpg`.
- **Dual-Mode Connection Engine**:
  1. **Nearby Wi-Fi / Hotspot P2P Jam (Offline / Zero-Internet Server)**:
     - Host device starts an embedded Dart `shelf_web_socket` server on the local network/hotspot and displays a 6-character code + scannable QR + automatic subnet discovery.
     - Guests on the same Wi-Fi or mobile hotspot connect directly to the host phone with `<20ms` latency.
  2. **Online Room Code Jam (Internet Relay)**:
     - Host or guests connect via a 6-character Room Code (`JAM-842`) or shareable link over a WebSocket room channel.
- **Real-Time Clock-Synced Playback**:
  - Syncs `track`, `isPlaying`, `positionMs`, and `timestampEpochMs`.
  - Automatic drift compensation: if a guest's playback position drifts by `>250ms`, the engine performs a smooth micro-seek.
- **Collaborative Shared Queue with Upvoting**:
  - Any participant can add tracks from YouTube Music / Add-ons to the shared queue and tap `🔥 / ▲` to upvote songs so the highest-voted track plays next.
- **Live Floating Emoji Bursts & In-Room Chat**:
  - Tapping reaction pills (`🔥`, `💜`, `🎧`, `✨`, `🚀`) launches animated floating emoji particles across every participant's screen.
  - Bottom glass `"Message..."` pill bar (from `480179846cdc9612bfa418471aac0e3d.jpg`) supports live text chat inside the jam session.

### 4.5 Screen 5 — 10-Band Equalizer, Radial Sleep Timer & Liquid Glass Settings
- **10-Band Graphic Equalizer (`EqualizerManager` port)**:
  - 10 vertical glass sliders (`31Hz` to `16kHz`, `-15 dB` to `+15 dB`) with `#C8E05B` lime active fill + preset pills (`Flat`, `Bass Boost`, `Vocal`, `Electronic`, `Rock`, `Custom`).
  - Hardware effects toggles & sliders: **Bass Boost**, **Virtualizer (3D Spatial)**, **Loudness Enhancer**, and **Volume Normalization**.
- **Radial Wheel Sleep Timer (Inspired by `f34b66dca4b01ceb42908e30050fa990.jpg`)**:
  - Interactive curved arc / radial wheel selector at the bottom of the timer sheet (`Off`, `15 min`, `30 min`, `45 min`, `60 min`, `End of Track`) with gentle 10-second volume fade-out.
- **Melo "Make It Yours" Customization**:
  - **YouTube Data API v3 Key Manager**: Dedicated glass card to enter, save, mask, and test your personal **YouTube API Key** (`AIzaSy...`), with runtime persistence and `--dart-define=YOUTUBE_API_KEY=...` support.
  - **Liquid Glass Tuner**: Live sliders for Glass `Transparency`, `Blur Radius (0–32dp)`, `Saturation`, and `Tint` (`Song Cover Art`, `Lime #C8E05B`, `Lavender #D5A8F8`, `Mint #8FE3BC`, `Monochrome`).
  - **Audio Quality & Add-ons**: Separate Wi-Fi and Mobile Data quality selectors (`Low`, `Normal`, `High 320kbps`, `Lossless FLAC Add-on`) and custom Add-on URL manager.
  - **Discord Rich Presence**: Kizzy-style Discord gateway status showing current song, cover art, and active Jamming Party state.

---

## 5. Multi-Source Streaming & Lyrics Protocols (From `aarush-io/melo`)

### 5.1 YouTube Data API v3 Key + InnerTube Stream Engine (`YouTubeClients` & `YouTubeMusicService`)

#### A. First-Class User YouTube API Key Support (`YOUTUBE_API_KEY`)
The app is architected to use your own **YouTube Data API v3 Key** (with an automatic fallback to InnerTube's public key if none is entered yet):
1. **Configuration Sources (Priority Order)**:
   - **In-App Settings UI**: Editable and persisted in **Settings (`Make It Yours`) → YouTube API Key** (`Hive` / `SharedPreferences`), complete with a **"Test API Key"** validation badge.
   - **Compile-Time Flag**: `const String.fromEnvironment('YOUTUBE_API_KEY')` (pass via `flutter run --dart-define=YOUTUBE_API_KEY=AIzaSy...`).
2. **YouTube Data API v3 Endpoints (Catalogue, Search, Charts & Playlists)**:
   - **Music Search**: `GET https://www.googleapis.com/youtube/v3/search?part=snippet&type=video&videoCategoryId=10&maxResults=25&q={query}&key={apiKey}`
   - **Trending Music Charts**: `GET https://www.googleapis.com/youtube/v3/videos?part=snippet,contentDetails,statistics&chart=mostPopular&videoCategoryId=10&regionCode={country}&maxResults=25&key={apiKey}` (parses ISO-8601 `contentDetails.duration` like `PT3M42S` and high-res `maxres`/`high` thumbnails).
   - **Playlists & Curated Shelves**: `GET https://www.googleapis.com/youtube/v3/playlists` & `/playlistItems?part=snippet,contentDetails&playlistId={id}&key={apiKey}`.
3. **Audio Stream Resolution via InnerTube Player Cascade (`YouTubeClients`)**:
   - Because YouTube Data API v3 returns metadata and `videoId`s (not raw audio bytes), `YouTubeMusicService.resolveStream(videoId)` resolves the actual playable audio stream (`m4a` / `opus`) by querying `https://www.youtube.com/youtubei/v1/player?prettyPrint=false&key={apiKey}` across Melo's ordered client cascade:
     1. `VISIONOS` (`clientName: "VISIONOS"`, `clientVersion: "0.1"`)
     2. `ANDROID_VR` (`clientName: "ANDROID_VR"`, `clientVersion: "1.65.10"`)
     3. `ANDROID` (`clientName: "ANDROID"`, `clientVersion: "21.02.35"`)
     4. `TVHTML5_SIMPLY_EMBEDDED` (`clientName: "TVHTML5_SIMPLY_EMBEDDED_PLAYER"`, `clientVersion: "2.0"`)
     5. `IOS` (`clientName: "IOS"`, `clientVersion: "21.02.3"`)
     6. `MWEB` & `WEB`

Each resolved stream caches its `visitorData` token and binds the exact client `User-Agent` header to the audio byte-range reader.

### 5.2 High-Bitrate / Lossless Add-on Stream Upgrade (`AddonResolver`)
- Runs in parallel with or ahead of standard streams when `Direct Source Stream` is enabled.
- Queries public high-bitrate endpoints (e.g., 320kbps AAC / lossless FLAC catalogues) and compares `StreamFormat` (`isLossless`, `bitDepth`, `sampleRateHz`, `kbps`).
- If an add-on stream errors or stalls, playback falls back to the YouTube Music stream at the **exact millisecond position** without interrupting the listener.

### 5.3 6-Provider Word-by-Word & Line-Synced Lyrics (`LyricsProviders`)
Queries providers in priority order:
1. **`lrc.red`** (`https://lrc.red/search.json` → `https://lrc.red/s/{isrc}.ttml`) — Apple-timed word-by-word TTML
2. **`BetterLyrics`** (`https://lyrics-api.boidu.dev/getLyrics`) — Word-by-word TTML
3. **`LyricsPlus`** (`/v2/lyrics/get` community mirrors) — Enhanced word-timed LRC
4. **`Unison`** (`https://unison.boidu.dev/lyrics`) — Word-timed lyrics
5. **`LRCLIB`** (`https://lrclib.net/api/get`) — Time-synced LRC
6. **`KuGou`** — Base64 LRC fallback

---

## 6. Project Directory Architecture

```text
lib/
├── main.dart
├── app.dart
├── core/
│   ├── theme/
│   │   ├── app_colors.dart              # Exact #0D0C14, #C8E05B, #D5A8F8, #3A125E tokens
│   │   ├── app_typography.dart          # Plus Jakarta Sans & JetBrains Mono scale
│   │   ├── artwork_palette.dart         # Cover art dominant/ambient color extraction
│   │   └── melo_glass.dart              # Frosted glass container, specular stroke & MeloSurfaceOptions
│   ├── widgets/
│   │   ├── ambient_spotlight_bg.dart    # Top-left pink/violet radial glow & Now Playing warm top bleed
│   │   ├── floating_glass_dock.dart     # 5-icon glass pill dock with #C8E05B active circle
│   │   └── dual_action_glass_pill.dart  # Compact floating ⏭ | 🔀 pill from My Music reference
├── data/
│   ├── models/
│   │   ├── track_model.dart             # Unified track (ytm:, addon:, local:) + StreamFormat badge
│   │   ├── playlist_model.dart
│   │   ├── lyrics_model.dart            # Word-timed TTML syllables & line-synced LRC
│   │   └── jam_models.dart              # JamRoom, Participant, SharedQueueItem, ChatMessage, EmojiBurst
│   ├── youtube/
│   │   ├── youtube_clients.dart         # VISIONOS, ANDROID_VR, ANDROID, TVHTML5, IOS, MWEB, WEB
│   │   └── youtube_music_client.dart    # Search, browse, continuations, visitorData & stream URLs
│   ├── addons/
│   │   └── addon_resolver.dart          # 320kbps AAC / FLAC stream resolver & seamless fallback
│   ├── lyrics/
│   │   ├── lyrics_providers.dart        # 6-provider cascade (lrc.red, BetterLyrics, LyricsPlus, Unison, LRCLIB, KuGou)
│   │   └── ttml_lrc_parser.dart         # TTML XML & enhanced LRC word-timing parser
│   ├── canvas/
│   │   └── canvas_repository.dart       # Apple Music / Spotify / Community looping motion cover lookup
│   ├── playback/
│   │   ├── melo_audio_handler.dart      # just_audio + audio_service lock-screen controls & queue
│   │   ├── equalizer_manager.dart       # 10-band EQ, BassBoost, Virtualizer, LoudnessEnhancer
│   │   └── local_library_service.dart   # Device audio indexer, offline downloads & Hive persistence
│   ├── jam/
│   │   └── jam_sync_engine.dart         # Local Wi-Fi shelf_web_socket P2P server + Online room relay
│   └── discord/
│       └── discord_rpc_service.dart     # Discord Rich Presence gateway
├── features/
│   ├── home/
│   │   ├── home_screen.dart             # Left phone in cf838086a48d34d4ba6d66850208b52d.jpg
│   │   └── widgets/
│   │       ├── curated_hero_carousel.dart
│   │       ├── category_pill_bar.dart
│   │       └── daily_playlist_row.dart
│   ├── player/
│   │   ├── now_playing_screen.dart      # Center phone in cf838086a48d34d4ba6d66850208b52d.jpg
│   │   ├── floating_pill_mini_player.dart
│   │   ├── full_lyrics_sheet.dart       # Word-by-word karaoke view & shareable lyrics card
│   │   └── eq_radial_timer_sheet.dart   # 10-band EQ + Radial arc wheel sleep timer
│   ├── library/
│   │   ├── my_music_screen.dart         # Right phone in cf838086a48d34d4ba6d66850208b52d.jpg
│   │   ├── artist_circle_grid.dart      # 2-column circular artist grid from Muzira
│   │   └── unified_search_screen.dart   # Multi-source search + mood tag cloud
│   ├── jam/
│   │   ├── jam_party_screen.dart        # Friend avatar bar, room code/QR, upvote queue, chat drawer
│   │   └── emoji_burst_overlay.dart
│   └── settings/
│       └── make_it_yours_screen.dart    # Liquid Glass sliders, Audio Quality, Add-ons, Discord RPC
```

---

## 7. Phased Implementation Plan

1. **Phase 1 — Project Scaffold & Bespoke Design System**:
   - Initialize Flutter Android project, configure permissions, and implement `AppColors`, `Plus Jakarta Sans` typography, `MeloGlass` frosted surfaces with `1px` specular borders, `AmbientSpotlightBg`, and the 5-icon `FloatingGlassDock` + `DualActionGlassPill` (`⏭ | 🔀`).
2. **Phase 2 — Multi-Client YouTube Music InnerTube + Add-on Streaming Engine**:
   - Port Melo's `YouTubeClients` cascade (`VISIONOS` → `ANDROID_VR` → `ANDROID` → `IOS` → `WEB`), `YouTubeMusicClient` search/trending/stream resolution, `AddonResolver` (320kbps AAC / lossless stream upgrades + fallback), and local audio file indexing.
3. **Phase 3 — Home Screen, My Music Library & Unified Search**:
   - Build `HomeScreen` (`"Hi, Samantha"`, `#C8E05B` filter chips, `#D5A8F8` `"Discover weekly"` lavender hero card with cutout portrait, `"Top daily playlists"` rows), `MyMusicScreen` (expandable *Kurate* track metadata rows, *Muzira* circular artist grid, floating `⏭ | 🔀` glass pill), and Unified Search with mood tag cloud.
4. **Phase 4 — Now Playing Screen, Looping Canvas & 6-Provider Word-by-Word Lyrics**:
   - Build the `NowPlayingScreen` matching the center mockup of `cf838086a48d34d4ba6d66850208b52d.jpg` (warm top artwork blur bleed, `260×260 dp` circular artwork/Canvas, 3-line inline faded lyrics preview, `#C8E05B` lime seek bar & 5-button transport row), floating pill mini-player, and full-screen word-by-word karaoke TTML/LRC sheet.
5. **Phase 5 — Jamming Party (Local Wi-Fi P2P + Online Room Code) & Live Chat/Reactions**:
   - Build the Jamming Party hub with the circular friend avatar row, dual-mode sync (embedded `shelf_web_socket` LAN/Hotspot server + Online Room Code relay), drift-compensated playback sync, collaborative upvote queue, floating emoji bursts, and live glass chat overlay.
6. **Phase 6 — 10-Band Equalizer, Radial Wheel Sleep Timer, Liquid Glass Tuner & Verification**:
   - Build the 10-band Equalizer + BassBoost + Virtualizer sheet, the radial arc wheel Sleep Timer, Melo's Liquid Glass customization sliders & Discord Rich Presence, and run `flutter analyze` & widget tests.
