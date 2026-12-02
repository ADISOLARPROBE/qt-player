import { Prisma, Song } from '@prisma/client';
import { prisma } from '../../config/prisma';
import { AppError } from '../../middleware/error.middleware';

export interface TrackDto {
  id: string;
  title: string;
  artist: string;
  album?: string;
  durationMs?: number;
  coverUrl?: string;
  streamUrl?: string;
  source?: string;
  genre?: string;
  channelId?: string;
  channelTitle?: string;
}

export function songToTrackDto(song: Song, isLiked = false): TrackDto & { isLiked: boolean } {
  return {
    id: song.externalId,
    title: song.title,
    artist: song.artist,
    album: song.album,
    durationMs: song.durationMs,
    coverUrl: song.coverUrl,
    streamUrl: song.streamUrl || song.externalId,
    source: song.source,
    genre: song.genre,
    channelId: song.channelId,
    channelTitle: song.channelTitle || song.artist,
    isLiked,
  };
}

export async function upsertSongRecord(
  tx: Prisma.TransactionClient | typeof prisma,
  dto: TrackDto
): Promise<Song> {
  const externalId = String(dto.id || '').trim();
  if (!externalId) {
    throw new AppError(400, 'INVALID_SONG', 'Song externalId is required.');
  }
  const title = String(dto.title || 'Untitled').trim();
  const artist = String(dto.artist || 'Unknown Artist').trim();

  return tx.song.upsert({
    where: { externalId },
    create: {
      externalId,
      title,
      artist,
      album: String(dto.album || 'Single').trim(),
      durationMs: Math.max(0, Number(dto.durationMs ?? 180000)),
      coverUrl: String(dto.coverUrl || '').trim(),
      streamUrl: String(dto.streamUrl || externalId).trim(),
      source: String(dto.source || 'youtube').trim(),
      genre: String(dto.genre || 'Music').trim(),
      channelId: String(dto.channelId || '').trim(),
      channelTitle: String(dto.channelTitle || artist).trim(),
    },
    update: {
      title,
      artist,
      coverUrl: dto.coverUrl ? String(dto.coverUrl).trim() : undefined,
      durationMs: dto.durationMs ? Math.max(0, Number(dto.durationMs)) : undefined,
      channelId: dto.channelId ? String(dto.channelId).trim() : undefined,
      channelTitle: dto.channelTitle ? String(dto.channelTitle).trim() : undefined,
    },
  });
}

export async function getBootstrapState(userId: string) {
  const [
    favoritesRows,
    playlistsRows,
    historyRows,
    historyTotal,
    searchRows,
    preferences,
    jamSessions,
  ] = await Promise.all([
    prisma.favorite.findMany({
      where: { userId },
      include: { song: true },
      orderBy: { createdAt: 'desc' },
    }),
    prisma.playlist.findMany({
      where: { userId },
      include: {
        songs: {
          include: { song: true },
          orderBy: { position: 'asc' },
        },
      },
      orderBy: { updatedAt: 'desc' },
    }),
    prisma.listeningHistory.findMany({
      where: { userId },
      include: { song: true },
      orderBy: { playedAt: 'desc' },
      take: 30,
    }),
    prisma.listeningHistory.count({ where: { userId } }),
    prisma.searchHistory.findMany({
      where: { userId },
      orderBy: { searchedAt: 'desc' },
      take: 25,
    }),
    prisma.userPreferences.findUnique({ where: { userId } }),
    prisma.jamRoomSession.findMany({
      where: { hostUserId: userId },
      orderBy: { createdAt: 'desc' },
      take: 15,
    }),
  ]);

  const likedIds = new Set(favoritesRows.map((f) => f.song.externalId));
  const favorites = favoritesRows.map((f) => songToTrackDto(f.song, true));

  const personalPlaylists = playlistsRows
    .filter((p) => !p.isSavedYoutube)
    .map((p) => ({
      id: p.id,
      title: p.title,
      description: p.description,
      coverUrl: p.coverUrl || p.songs[0]?.song.coverUrl || '',
      createdAt: p.createdAt,
      updatedAt: p.updatedAt,
      tracks: p.songs.map((ps) =>
        songToTrackDto(ps.song, likedIds.has(ps.song.externalId))
      ),
    }));

  const savedYoutubePlaylists = playlistsRows
    .filter((p) => p.isSavedYoutube)
    .map((p) => ({
      id: p.id,
      youtubePlaylistId: p.youtubePlaylistId ?? '',
      title: p.title,
      description: p.description,
      coverUrl: p.coverUrl,
      createdAt: p.createdAt,
    }));

  const history = historyRows.map((h) => ({
    id: h.id,
    playedAt: h.playedAt,
    positionMs: h.positionMs,
    track: songToTrackDto(h.song, likedIds.has(h.song.externalId)),
  }));

  // Deduplicated recentlyPlayed list (most recent first, max 20)
  const seenRecent = new Set<string>();
  const recentlyPlayed: ReturnType<typeof songToTrackDto>[] = [];
  for (const h of historyRows) {
    if (!seenRecent.has(h.song.externalId)) {
      seenRecent.add(h.song.externalId);
      recentlyPlayed.push(
        songToTrackDto(h.song, likedIds.has(h.song.externalId))
      );
      if (recentlyPlayed.length >= 20) break;
    }
  }

  return {
    favorites,
    playlists: personalPlaylists,
    savedYoutubePlaylists,
    recentlyPlayed,
    listeningHistory: {
      items: history,
      total: historyTotal,
      page: 1,
      limit: 30,
    },
    searchHistory: searchRows.map((s) => ({
      id: s.id,
      query: s.query,
      track: s.trackJson ? safeParseJson(s.trackJson) : null,
      searchedAt: s.searchedAt,
    })),
    preferences: preferences ?? null,
    jamHistory: jamSessions,
  };
}

function safeParseJson(raw: string): unknown {
  try {
    return JSON.parse(raw);
  } catch {
    return null;
  }
}

export async function addFavorite(userId: string, track: TrackDto) {
  const song = await upsertSongRecord(prisma, track);
  await prisma.favorite.upsert({
    where: { userId_songId: { userId, songId: song.id } },
    create: { userId, songId: song.id },
    update: {},
  });
  return songToTrackDto(song, true);
}

export async function removeFavorite(userId: string, externalSongId: string) {
  const song = await prisma.song.findUnique({
    where: { externalId: externalSongId },
  });
  if (!song) return;
  await prisma.favorite.deleteMany({
    where: { userId, songId: song.id },
  });
}

export async function createOrGetPlaylist(
  userId: string,
  params: {
    id?: string;
    title: string;
    description?: string;
    coverUrl?: string;
  }
) {
  const title = String(params.title || 'My Playlist').trim() || 'My Playlist';
  const description = String(params.description || '').trim();
  const coverUrl = String(params.coverUrl || '').trim();

  if (params.id && params.id.length <= 64) {
    const existing = await prisma.playlist.findFirst({
      where: { id: params.id, userId },
    });
    if (existing) {
      return prisma.playlist.update({
        where: { id: existing.id },
        data: { title, description, coverUrl: coverUrl || existing.coverUrl },
      });
    }
  }

  return prisma.playlist.create({
    data: {
      ...(params.id && isUuidLike(params.id) ? { id: params.id } : {}),
      userId,
      title,
      description,
      coverUrl,
      isSavedYoutube: false,
    },
  });
}

function isUuidLike(val: string): boolean {
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(
    val
  );
}

async function assertPlaylistOwnership(userId: string, playlistId: string) {
  const playlist = await prisma.playlist.findUnique({
    where: { id: playlistId },
  });
  if (!playlist) {
    throw new AppError(404, 'PLAYLIST_NOT_FOUND', 'Playlist not found.');
  }
  if (playlist.userId !== userId) {
    throw new AppError(
      403,
      'FORBIDDEN',
      'You do not have permission to modify this playlist.'
    );
  }
  return playlist;
}

export async function updateUserPlaylist(
  userId: string,
  playlistId: string,
  params: {
    title?: string;
    description?: string;
    coverUrl?: string;
    orderedExternalSongIds?: string[];
  }
) {
  await assertPlaylistOwnership(userId, playlistId);

  await prisma.$transaction(async (tx) => {
    const data: Prisma.PlaylistUpdateInput = {};
    if (typeof params.title === 'string' && params.title.trim()) {
      data.title = params.title.trim();
    }
    if (typeof params.description === 'string') {
      data.description = params.description.trim();
    }
    if (typeof params.coverUrl === 'string') {
      data.coverUrl = params.coverUrl.trim();
    }
    if (Object.keys(data).length > 0) {
      await tx.playlist.update({ where: { id: playlistId }, data });
    }

    if (Array.isArray(params.orderedExternalSongIds)) {
      const existingSongs = await tx.playlistSong.findMany({
        where: { playlistId },
        include: { song: true },
      });
      const byExt = new Map(existingSongs.map((ps) => [ps.song.externalId, ps]));
      let pos = 0;
      for (const extId of params.orderedExternalSongIds) {
        const entry = byExt.get(extId);
        if (entry) {
          await tx.playlistSong.update({
            where: { id: entry.id },
            data: { position: pos++ },
          });
          byExt.delete(extId);
        }
      }
      for (const remaining of byExt.values()) {
        await tx.playlistSong.update({
          where: { id: remaining.id },
          data: { position: pos++ },
        });
      }
    }
  });
}

export async function deleteUserPlaylist(userId: string, playlistId: string) {
  const existing = await prisma.playlist.findUnique({
    where: { id: playlistId },
  });
  if (!existing) return;
  if (existing.userId !== userId) {
    throw new AppError(
      403,
      'FORBIDDEN',
      'You do not have permission to delete this playlist.'
    );
  }
  await prisma.playlist.delete({ where: { id: playlistId } });
}

export async function addSongToPlaylist(
  userId: string,
  playlistId: string,
  track: TrackDto
) {
  await assertPlaylistOwnership(userId, playlistId);
  const song = await upsertSongRecord(prisma, track);

  const count = await prisma.playlistSong.count({ where: { playlistId } });
  await prisma.playlistSong.upsert({
    where: { playlistId_songId: { playlistId, songId: song.id } },
    create: {
      playlistId,
      songId: song.id,
      position: count,
    },
    update: {},
  });

  await prisma.playlist.update({
    where: { id: playlistId },
    data: { updatedAt: new Date() },
  });
}

export async function removeSongFromPlaylist(
  userId: string,
  playlistId: string,
  externalSongId: string
) {
  await assertPlaylistOwnership(userId, playlistId);
  const song = await prisma.song.findUnique({
    where: { externalId: externalSongId },
  });
  if (!song) return;
  await prisma.playlistSong.deleteMany({
    where: { playlistId, songId: song.id },
  });
}

export async function saveYoutubePlaylist(
  userId: string,
  params: {
    youtubePlaylistId: string;
    title: string;
    description?: string;
    coverUrl?: string;
  }
) {
  const ytId = String(params.youtubePlaylistId || '').trim();
  if (!ytId) {
    throw new AppError(400, 'INVALID_PLAYLIST', 'youtubePlaylistId is required.');
  }
  return prisma.playlist.upsert({
    where: {
      userId_youtubePlaylistId: { userId, youtubePlaylistId: ytId },
    },
    create: {
      userId,
      youtubePlaylistId: ytId,
      isSavedYoutube: true,
      title: String(params.title || 'YouTube Playlist').trim(),
      description: String(params.description || '').trim(),
      coverUrl: String(params.coverUrl || '').trim(),
    },
    update: {
      title: String(params.title || 'YouTube Playlist').trim(),
      coverUrl: params.coverUrl ? String(params.coverUrl).trim() : undefined,
    },
  });
}

export async function unsaveYoutubePlaylist(
  userId: string,
  youtubePlaylistId: string
) {
  await prisma.playlist.deleteMany({
    where: {
      userId,
      youtubePlaylistId: youtubePlaylistId.trim(),
      isSavedYoutube: true,
    },
  });
}

export async function getPaginatedHistory(
  userId: string,
  page = 1,
  limit = 25
) {
  const safePage = Math.max(1, page);
  const safeLimit = Math.min(100, Math.max(1, limit));
  const skip = (safePage - 1) * safeLimit;

  const [rows, total, favs] = await Promise.all([
    prisma.listeningHistory.findMany({
      where: { userId },
      include: { song: true },
      orderBy: { playedAt: 'desc' },
      skip,
      take: safeLimit,
    }),
    prisma.listeningHistory.count({ where: { userId } }),
    prisma.favorite.findMany({
      where: { userId },
      include: { song: { select: { externalId: true } } },
    }),
  ]);

  const likedSet = new Set(favs.map((f) => f.song.externalId));
  return {
    items: rows.map((h) => ({
      id: h.id,
      playedAt: h.playedAt,
      positionMs: h.positionMs,
      track: songToTrackDto(h.song, likedSet.has(h.song.externalId)),
    })),
    total,
    page: safePage,
    limit: safeLimit,
    hasMore: skip + rows.length < total,
  };
}

export async function recordListeningHistory(
  userId: string,
  track: TrackDto,
  positionMs = 0,
  playedAtIso?: string
) {
  const song = await upsertSongRecord(prisma, track);
  const playedAt = playedAtIso ? new Date(playedAtIso) : new Date();

  // Deduplicate rapid consecutive plays of the exact same song within 45 seconds
  const latest = await prisma.listeningHistory.findFirst({
    where: { userId },
    orderBy: { playedAt: 'desc' },
  });
  if (
    latest &&
    latest.songId === song.id &&
    Math.abs(playedAt.getTime() - latest.playedAt.getTime()) < 45000
  ) {
    return prisma.listeningHistory.update({
      where: { id: latest.id },
      data: { playedAt, positionMs: Math.max(0, positionMs) },
    });
  }

  return prisma.listeningHistory.create({
    data: {
      userId,
      songId: song.id,
      positionMs: Math.max(0, positionMs),
      playedAt: isNaN(playedAt.getTime()) ? new Date() : playedAt,
    },
  });
}

export async function deleteHistoryEntry(userId: string, historyId: string) {
  const row = await prisma.listeningHistory.findUnique({
    where: { id: historyId },
  });
  if (!row) return;
  if (row.userId !== userId) {
    throw new AppError(403, 'FORBIDDEN', 'Cannot delete another user history.');
  }
  await prisma.listeningHistory.delete({ where: { id: historyId } });
}

export async function clearAllHistory(userId: string) {
  await prisma.listeningHistory.deleteMany({ where: { userId } });
}

export async function upsertSearchHistory(
  userId: string,
  query: string,
  track?: TrackDto
) {
  const clean = query.trim();
  if (!clean) return null;
  const trackJson = track ? JSON.stringify(track) : null;
  return prisma.searchHistory.upsert({
    where: { userId_query: { userId, query: clean } },
    create: {
      userId,
      query: clean,
      trackJson,
      searchedAt: new Date(),
    },
    update: {
      trackJson: trackJson ?? undefined,
      searchedAt: new Date(),
    },
  });
}

export async function deleteSearchEntry(userId: string, idOrQuery: string) {
  await prisma.searchHistory.deleteMany({
    where: {
      userId,
      OR: [{ id: idOrQuery }, { query: idOrQuery }],
    },
  });
}

export async function clearSearchHistory(userId: string) {
  await prisma.searchHistory.deleteMany({ where: { userId } });
}

export async function upsertUserPreferences(
  userId: string,
  payload: Record<string, unknown>
) {
  const updateData: Prisma.UserPreferencesUpdateInput = {};
  if (typeof payload.wifiQuality === 'string') {
    updateData.wifiQuality = payload.wifiQuality;
  }
  if (typeof payload.mobileQuality === 'string') {
    updateData.mobileQuality = payload.mobileQuality;
  }
  if (typeof payload.eqEnabled === 'boolean') {
    updateData.eqEnabled = payload.eqEnabled;
  }
  if (typeof payload.eqPreset === 'string') {
    updateData.eqPreset = payload.eqPreset;
  }
  if (Array.isArray(payload.eqBands)) {
    updateData.eqBandsJson = JSON.stringify(payload.eqBands);
  }
  if (typeof payload.bassBoostStrength === 'number') {
    updateData.bassBoostStrength = Math.round(payload.bassBoostStrength);
  }
  if (typeof payload.virtualizerStrength === 'number') {
    updateData.virtualizerStrength = Math.round(payload.virtualizerStrength);
  }
  if (typeof payload.loudnessGainMb === 'number') {
    updateData.loudnessGainMb = Math.round(payload.loudnessGainMb);
  }
  if (typeof payload.preampDb === 'number') {
    updateData.preampDb = payload.preampDb;
  }
  if (typeof payload.volumeNormalization === 'boolean') {
    updateData.volumeNormalization = payload.volumeNormalization;
  }
  if (Array.isArray(payload.lastQueue)) {
    updateData.lastQueueJson = JSON.stringify(payload.lastQueue.slice(0, 50));
  }
  if (payload.lastTrack && typeof payload.lastTrack === 'object') {
    updateData.lastTrackJson = JSON.stringify(payload.lastTrack);
  }
  if (typeof payload.lastPositionMs === 'number') {
    updateData.lastPositionMs = Math.max(0, Math.round(payload.lastPositionMs));
  }

  return prisma.userPreferences.upsert({
    where: { userId },
    create: {
      userId,
      wifiQuality: String(payload.wifiQuality ?? 'high'),
      mobileQuality: String(payload.mobileQuality ?? 'normal'),
      eqEnabled: Boolean(payload.eqEnabled ?? true),
      eqPreset: String(payload.eqPreset ?? 'Flat'),
      eqBandsJson: Array.isArray(payload.eqBands)
          ? JSON.stringify(payload.eqBands)
          : '[0,0,0,0,0,0,0,0,0,0]',
      bassBoostStrength: Number(payload.bassBoostStrength ?? 350),
      virtualizerStrength: Number(payload.virtualizerStrength ?? 280),
      loudnessGainMb: Number(payload.loudnessGainMb ?? 200),
      preampDb: Number(payload.preampDb ?? 0),
      volumeNormalization: Boolean(payload.volumeNormalization ?? true),
      lastQueueJson: Array.isArray(payload.lastQueue)
          ? JSON.stringify(payload.lastQueue.slice(0, 50))
          : '[]',
      lastTrackJson:
          payload.lastTrack && typeof payload.lastTrack === 'object'
              ? JSON.stringify(payload.lastTrack)
              : null,
      lastPositionMs: Math.max(0, Number(payload.lastPositionMs ?? 0)),
    },
    update: updateData,
  });
}

export interface OfflineMutationDto {
  id: string;
  type: string;
  payload: Record<string, unknown>;
  createdAt?: string;
}

export async function processOfflineBatch(
  userId: string,
  mutations: OfflineMutationDto[]
): Promise<{ processedIds: string[] }> {
  const processedIds: string[] = [];

  for (const m of mutations) {
    const mutId = String(m.id || '').trim();
    if (!mutId) continue;

    const already = await prisma.processedMutation.findUnique({
      where: { id: mutId },
    });
    if (already) {
      processedIds.push(mutId);
      continue;
    }

    const p = m.payload ?? {};
    switch (m.type) {
      case 'LIKE_SONG':
        if (p.track) await addFavorite(userId, p.track as TrackDto);
        break;
      case 'UNLIKE_SONG':
        if (p.songId) await removeFavorite(userId, String(p.songId));
        break;
      case 'CREATE_PLAYLIST':
        await createOrGetPlaylist(userId, {
          id: p.id ? String(p.id) : undefined,
          title: String(p.title ?? 'My Playlist'),
          description: String(p.description ?? ''),
          coverUrl: String(p.coverUrl ?? ''),
        });
        break;
      case 'UPDATE_PLAYLIST':
        if (p.playlistId) {
          await updateUserPlaylist(userId, String(p.playlistId), {
            title: typeof p.title === 'string' ? p.title : undefined,
            description:
                typeof p.description === 'string' ? p.description : undefined,
            orderedExternalSongIds: Array.isArray(p.orderedExternalSongIds)
                ? (p.orderedExternalSongIds as string[])
                : undefined,
          }).catch(() => {});
        }
        break;
      case 'DELETE_PLAYLIST':
        if (p.playlistId) {
          await deleteUserPlaylist(userId, String(p.playlistId)).catch(() => {});
        }
        break;
      case 'ADD_PLAYLIST_SONG':
        if (p.playlistId && p.track) {
          await addSongToPlaylist(
            userId,
            String(p.playlistId),
            p.track as TrackDto
          ).catch(() => {});
        }
        break;
      case 'REMOVE_PLAYLIST_SONG':
        if (p.playlistId && p.songId) {
          await removeSongFromPlaylist(
            userId,
            String(p.playlistId),
            String(p.songId)
          ).catch(() => {});
        }
        break;
      case 'SAVE_YT_PLAYLIST':
        if (p.youtubePlaylistId) {
          await saveYoutubePlaylist(userId, {
            youtubePlaylistId: String(p.youtubePlaylistId),
            title: String(p.title ?? 'YouTube Playlist'),
            description: String(p.description ?? ''),
            coverUrl: String(p.coverUrl ?? ''),
          });
        }
        break;
      case 'UNSAVE_YT_PLAYLIST':
        if (p.youtubePlaylistId) {
          await unsaveYoutubePlaylist(userId, String(p.youtubePlaylistId));
        }
        break;
      case 'RECORD_HISTORY':
        if (p.track) {
          await recordListeningHistory(
            userId,
            p.track as TrackDto,
            Number(p.positionMs ?? 0),
            typeof p.playedAt === 'string' ? p.playedAt : m.createdAt
          );
        }
        break;
      case 'DELETE_HISTORY_ITEM':
        if (p.historyId) {
          await deleteHistoryEntry(userId, String(p.historyId)).catch(() => {});
        }
        break;
      case 'CLEAR_HISTORY':
        await clearAllHistory(userId);
        break;
      case 'ADD_SEARCH_HISTORY':
        if (p.query) {
          await upsertSearchHistory(
            userId,
            String(p.query),
            p.track as TrackDto | undefined
          );
        }
        break;
      case 'DELETE_SEARCH_HISTORY':
        if (p.idOrQuery) {
          await deleteSearchEntry(userId, String(p.idOrQuery));
        }
        break;
      case 'CLEAR_SEARCH_HISTORY':
        await clearSearchHistory(userId);
        break;
      case 'UPDATE_PREFERENCES':
        await upsertUserPreferences(userId, p);
        break;
      default:
        break;
    }

    await prisma.processedMutation
      .create({
        data: { id: mutId, userId },
      })
      .catch(() => {});

    processedIds.push(mutId);
  }

  return { processedIds };
}
