<div align="center">
  <img src="docs/assets/logo.jpg" alt="QT Player Logo" width="128" height="128" style="border-radius: 28px;" />
  <h1>QT Player</h1>
  <p>
    <strong>An open-source Android music player built with Flutter, Riverpod &amp; just_audio</strong><br/>
    Unifying local audio files, on-demand YouTube streaming, Spotify playlist imports, synced lyrics, studio EQ, and real-time Jamming Party rooms.
  </p>

  <p>
    <img src="https://img.shields.io/badge/Flutter-3.x-02569B?style=for-the-badge&logo=flutter&logoColor=white" alt="Flutter" />
    <img src="https://img.shields.io/badge/Dart-3.2+-0175C2?style=for-the-badge&logo=dart&logoColor=white" alt="Dart" />
    <img src="https://img.shields.io/badge/Node.js-Express%20%2B%20TS-339933?style=for-the-badge&logo=node.js&logoColor=white" alt="Node.js" />
    <img src="https://img.shields.io/badge/PostgreSQL-Prisma-4169E1?style=for-the-badge&logo=postgresql&logoColor=white" alt="PostgreSQL" />
    <img src="https://img.shields.io/badge/License-MIT-FF2D3B?style=for-the-badge" alt="MIT License" />
  </p>
</div>

---

## Screenshots

<table>
  <tr>
    <td align="center" width="25%">
      <img src="docs/assets/home.jpg" alt="Home Screen" width="100%" /><br/>
      <sub><b>Home &amp; World Trending</b></sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/assets/now-playing.jpg" alt="Now Playing Waveform" width="100%" /><br/>
      <sub><b>Waveform Now Playing</b></sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/assets/lyrics.jpg" alt="Synced Lyrics" width="100%" /><br/>
      <sub><b>Synced Lyrics</b></sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/assets/equalizer.jpg" alt="10-Band Equalizer" width="100%" /><br/>
      <sub><b>10-Band Studio EQ</b></sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="25%">
      <img src="docs/assets/explore.jpg" alt="Explore & Top Charts" width="100%" /><br/>
      <sub><b>Explore &amp; Top Charts</b></sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/assets/playlist.jpg" alt="Playlist Detail" width="100%" /><br/>
      <sub><b>Playlists &amp; Imports</b></sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/assets/party-lobby.png" alt="Jamming Party Lobby" width="100%" /><br/>
      <sub><b>Jamming Party Lobby</b></sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/assets/party-room.jpg" alt="Live Jam Room" width="100%" /><br/>
      <sub><b>Live Synced Jam Room</b></sub>
    </td>
  </tr>
</table>

---

## Key Features

- **Unified Multi-Source Playback (`Local` + `YouTube` + `Matched`)**
  - Direct playback for local device audio files and `content://` URIs.
  - Pure-Dart YouTube search and audio-only stream extraction via `youtube_explode_dart` (`YouTubeAudioService`) with an in-memory TTL stream cache — **no YouTube Data API key required**.
  - Ephemeral signed stream URLs are never written to disk or PostgreSQL; permanent locators are stored instead and resolved just-in-time on playback.
  - Automatic HTTP 403 / expired-URL cache invalidation & retry, plus background next-track pre-resolution near the end of the active song.
- **Discovery & Home**
  - **World Trending** cover-flow carousel on Home, plus India Daily Top Music Videos, Featured Playlists, and Recommended Channels.
  - Unified **Explore** search across YouTube songs, local device tracks, and channels, with mood quick-chips and persistent search history.
- **Spotify Playlist Link Importer**
  - Paste any public Spotify playlist URL (`open.spotify.com/playlist/...`) in **Library → Playlists** to extract tracks and match them to playable YouTube audio without needing a Spotify API key.
- **Interactive Waveform Player & Studio Equalizer**
  - Cinema dark Now Playing screen with interactive multi-bar waveform scrubber, synced YouTube Music Video Canvas toggle, and full-screen **Synced Lyrics** (`LRCLIB`, `LyricsPlus`, `BetterLyrics`) with `-0.5s` / `+0.5s` offset nudge.
  - 10-band Equalizer & DSP studio sheet (`AudioLabEqSheet`) with Bass Boost, Virtualizer, Preamp, Loudness, presets, and Sleep Timer.
- **Dual-Mode Jamming Party**
  - **Online Room Code**: Real-time synchronized playback, queue, and reactions over Socket.IO.
  - **Nearby Wi-Fi P2P**: Local WebSocket host/guest sync on the same Wi-Fi network.
- **Persistent JWT Auth & Offline-First Cloud Sync**
  - Registration, Login, Logout, and 2-step **Forgot Password** (6-digit reset code, optional Resend email delivery via `RESEND_API_KEY`).
  - Access + rotating Refresh tokens stored with `flutter_secure_storage` + Hive mirror, single-flight 401 refresh mutex, and optimistic offline startup.
  - Offline mutation outbox that queues likes, playlists, history, and search queries and reconciles idempotently on reconnect.

---

## Tech Stack

| Layer | Technologies |
| --- | --- |
| **Mobile App** | Flutter, Dart (`>=3.2.0`), Riverpod, `just_audio`, `audio_service`, `audio_session`, `youtube_explode_dart`, `dio`, `flutter_secure_storage`, `hive_flutter`, `socket_io_client` |
| **Backend API** | Node.js, Express, TypeScript, Socket.IO, JWT (`jsonwebtoken`), `bcryptjs` |
| **Database** | PostgreSQL + Prisma ORM |

---

## Project Structure

```text
├── android/                     # Android native config, adaptive icons & MediaService
├── backend/                     # Node.js + Express + TypeScript + Prisma backend
│   ├── prisma/schema.prisma     # PostgreSQL models (User, RefreshToken, PasswordResetToken, Playlist, etc.)
│   └── src/
│       ├── config/              # Env & Prisma client
│       ├── middleware/          # JWT auth & error middleware
│       └── modules/
│           ├── auth/            # Register, Login, Refresh, Logout, Forgot/Reset Password
│           ├── jam/             # Socket.IO Jamming Party room sync
│           ├── sync/            # Offline-first bootstrap & idempotent batch outbox
│           └── user/            # Protected user profile endpoints
├── docs/assets/                 # Logo & app screenshots for README
├── lib/
│   ├── app.dart                 # Root QtMusicApp & 5-tab MainShellScreen
│   ├── core/                    # Theme, palette extraction, platform bridge, shared widgets
│   ├── data/
│   │   ├── auth/                # AuthController, AuthRepository, AuthApiClient, TokenStorage
│   │   ├── jam/                 # Socket.IO + LAN P2P JamSyncService
│   │   ├── lyrics/              # Multi-provider synced lyrics & TTML/LRC parser
│   │   ├── models/              # Unified MusicTrack (local, youtube, matched) & PlaylistModel
│   │   ├── playback/            # QtPlayerController, EqualizerManager, LocalLibraryService
│   │   ├── spotify/             # Public Spotify playlist link importer
│   │   └── youtube/             # YouTubeAudioService (youtube_explode_dart) & InnerTube service
│   └── features/                # Home, Explore, Library, Jam Party, Player, Lyrics, EQ, Profile, Auth
└── test/widget_test.dart          # Unit & widget tests (sync outbox, persistent auth, UI, TrackSource)
```

---

## Getting Started

### Prerequisites
- **Flutter SDK** (`>= 3.2.0`) & Android SDK (`minSdk 24`, `compileSdk 36`)
- **Node.js** (`>= 18`) & **PostgreSQL**

### 1. Backend Setup

```bash
cd backend
npm install
cp .env.example .env
```

Edit `backend/.env` with your PostgreSQL `DATABASE_URL` and strong `JWT_ACCESS_SECRET` / `JWT_REFRESH_SECRET` values. Optionally add `RESEND_API_KEY` if you want password reset codes emailed automatically (without it, the reset code is returned in the API response for local/testing use).

Push the Prisma schema and start the server:

```bash
npx prisma generate
npx prisma db push
npm run dev
```

To build for production:

```bash
npm run build
npm start
```

### 2. Flutter App Setup

```bash
flutter pub get
flutter run
```

To point the app at your own backend URL instead of the default:

```bash
flutter run --dart-define=API_BASE_URL=https://your-backend-url.com
```

To build a release APK:

```bash
flutter build apk --release
```

---

## Verification & Tests

Run static analysis and the test suite:

```bash
flutter analyze lib test
flutter test --no-pub
```

And for the backend:

```bash
cd backend
npm run build
```

---

## Contributing

Contributions are welcome! Please read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request.

## License

This project is open source and licensed under the [MIT License](LICENSE).
