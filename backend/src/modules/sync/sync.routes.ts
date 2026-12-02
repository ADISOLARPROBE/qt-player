import { Router } from 'express';
import { requireAuth } from '../../middleware/auth.middleware';
import {
  handleAddFavorite,
  handleAddPlaylistSong,
  handleAddSearchHistory,
  handleBatchSync,
  handleBootstrap,
  handleClearHistory,
  handleClearSearchHistory,
  handleCreatePlaylist,
  handleDeleteHistoryItem,
  handleDeletePlaylist,
  handleDeleteSearchItem,
  handleGetHistory,
  handlePutPreferences,
  handleRecordHistory,
  handleRemoveFavorite,
  handleRemovePlaylistSong,
  handleSaveYoutubePlaylist,
  handleUnsaveYoutubePlaylist,
  handleUpdatePlaylist,
} from './sync.controller';

export const syncRouter = Router();

syncRouter.use(requireAuth);

syncRouter.get('/bootstrap', handleBootstrap);
syncRouter.post('/batch', handleBatchSync);

syncRouter.post('/favorites', handleAddFavorite);
syncRouter.delete('/favorites/:songId', handleRemoveFavorite);

syncRouter.post('/playlists', handleCreatePlaylist);
syncRouter.patch('/playlists/:id', handleUpdatePlaylist);
syncRouter.delete('/playlists/:id', handleDeletePlaylist);
syncRouter.post('/playlists/:id/songs', handleAddPlaylistSong);
syncRouter.delete('/playlists/:id/songs/:songId', handleRemovePlaylistSong);

syncRouter.post('/youtube-playlists', handleSaveYoutubePlaylist);
syncRouter.delete('/youtube-playlists/:youtubePlaylistId', handleUnsaveYoutubePlaylist);

syncRouter.get('/history', handleGetHistory);
syncRouter.post('/history', handleRecordHistory);
syncRouter.delete('/history/:id', handleDeleteHistoryItem);
syncRouter.delete('/history', handleClearHistory);

syncRouter.post('/search-history', handleAddSearchHistory);
syncRouter.delete('/search-history/:idOrQuery', handleDeleteSearchItem);
syncRouter.delete('/search-history', handleClearSearchHistory);

syncRouter.put('/preferences', handlePutPreferences);
