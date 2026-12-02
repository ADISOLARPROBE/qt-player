import { NextFunction, Response } from 'express';
import { AuthenticatedRequest } from '../../middleware/auth.middleware';
import {
  addFavorite,
  addSongToPlaylist,
  clearAllHistory,
  clearSearchHistory,
  createOrGetPlaylist,
  deleteHistoryEntry,
  deleteSearchEntry,
  deleteUserPlaylist,
  getBootstrapState,
  getPaginatedHistory,
  OfflineMutationDto,
  processOfflineBatch,
  recordListeningHistory,
  removeFavorite,
  removeSongFromPlaylist,
  saveYoutubePlaylist,
  TrackDto,
  unsaveYoutubePlaylist,
  updateUserPlaylist,
  upsertSearchHistory,
  upsertUserPreferences,
} from './sync.service';

export async function handleBootstrap(
  req: AuthenticatedRequest,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    const data = await getBootstrapState(req.user!.id);
    res.status(200).json(data);
  } catch (err) {
    next(err);
  }
}

export async function handleBatchSync(
  req: AuthenticatedRequest,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    const mutations = Array.isArray(req.body?.mutations)
      ? (req.body.mutations as OfflineMutationDto[])
      : [];
    const result = await processOfflineBatch(req.user!.id, mutations);
    const snapshot = await getBootstrapState(req.user!.id);
    res.status(200).json({ ...result, snapshot });
  } catch (err) {
    next(err);
  }
}

export async function handleAddFavorite(
  req: AuthenticatedRequest,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    const track = await addFavorite(req.user!.id, req.body?.track as TrackDto);
    res.status(200).json({ track });
  } catch (err) {
    next(err);
  }
}

export async function handleRemoveFavorite(
  req: AuthenticatedRequest,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    await removeFavorite(req.user!.id, decodeURIComponent(req.params.songId));
    res.status(200).json({ ok: true });
  } catch (err) {
    next(err);
  }
}

export async function handleCreatePlaylist(
  req: AuthenticatedRequest,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    const playlist = await createOrGetPlaylist(req.user!.id, req.body ?? {});
    res.status(201).json({ playlist });
  } catch (err) {
    next(err);
  }
}

export async function handleUpdatePlaylist(
  req: AuthenticatedRequest,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    await updateUserPlaylist(req.user!.id, req.params.id, req.body ?? {});
    res.status(200).json({ ok: true });
  } catch (err) {
    next(err);
  }
}

export async function handleDeletePlaylist(
  req: AuthenticatedRequest,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    await deleteUserPlaylist(req.user!.id, req.params.id);
    res.status(200).json({ ok: true });
  } catch (err) {
    next(err);
  }
}

export async function handleAddPlaylistSong(
  req: AuthenticatedRequest,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    await addSongToPlaylist(
      req.user!.id,
      req.params.id,
      req.body?.track as TrackDto
    );
    res.status(200).json({ ok: true });
  } catch (err) {
    next(err);
  }
}

export async function handleRemovePlaylistSong(
  req: AuthenticatedRequest,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    await removeSongFromPlaylist(
      req.user!.id,
      req.params.id,
      decodeURIComponent(req.params.songId)
    );
    res.status(200).json({ ok: true });
  } catch (err) {
    next(err);
  }
}

export async function handleSaveYoutubePlaylist(
  req: AuthenticatedRequest,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    const saved = await saveYoutubePlaylist(req.user!.id, req.body ?? {});
    res.status(200).json({ playlist: saved });
  } catch (err) {
    next(err);
  }
}

export async function handleUnsaveYoutubePlaylist(
  req: AuthenticatedRequest,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    await unsaveYoutubePlaylist(
      req.user!.id,
      decodeURIComponent(req.params.youtubePlaylistId)
    );
    res.status(200).json({ ok: true });
  } catch (err) {
    next(err);
  }
}

export async function handleGetHistory(
  req: AuthenticatedRequest,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    const page = Number(req.query.page ?? 1);
    const limit = Number(req.query.limit ?? 25);
    const data = await getPaginatedHistory(req.user!.id, page, limit);
    res.status(200).json(data);
  } catch (err) {
    next(err);
  }
}

export async function handleRecordHistory(
  req: AuthenticatedRequest,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    const entry = await recordListeningHistory(
      req.user!.id,
      req.body?.track as TrackDto,
      Number(req.body?.positionMs ?? 0),
      typeof req.body?.playedAt === 'string' ? req.body.playedAt : undefined
    );
    res.status(201).json({ entry });
  } catch (err) {
    next(err);
  }
}

export async function handleDeleteHistoryItem(
  req: AuthenticatedRequest,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    await deleteHistoryEntry(req.user!.id, req.params.id);
    res.status(200).json({ ok: true });
  } catch (err) {
    next(err);
  }
}

export async function handleClearHistory(
  req: AuthenticatedRequest,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    await clearAllHistory(req.user!.id);
    res.status(200).json({ ok: true });
  } catch (err) {
    next(err);
  }
}

export async function handleAddSearchHistory(
  req: AuthenticatedRequest,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    const entry = await upsertSearchHistory(
      req.user!.id,
      String(req.body?.query ?? ''),
      req.body?.track as TrackDto | undefined
    );
    res.status(200).json({ entry });
  } catch (err) {
    next(err);
  }
}

export async function handleDeleteSearchItem(
  req: AuthenticatedRequest,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    await deleteSearchEntry(
      req.user!.id,
      decodeURIComponent(req.params.idOrQuery)
    );
    res.status(200).json({ ok: true });
  } catch (err) {
    next(err);
  }
}

export async function handleClearSearchHistory(
  req: AuthenticatedRequest,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    await clearSearchHistory(req.user!.id);
    res.status(200).json({ ok: true });
  } catch (err) {
    next(err);
  }
}

export async function handlePutPreferences(
  req: AuthenticatedRequest,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    const prefs = await upsertUserPreferences(req.user!.id, req.body ?? {});
    res.status(200).json({ preferences: prefs });
  } catch (err) {
    next(err);
  }
}
