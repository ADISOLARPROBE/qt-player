import crypto from 'crypto';
import { Server as HttpServer } from 'http';
import { Server, Socket } from 'socket.io';
import { prisma } from '../../config/prisma';
import { verifyAccessToken } from '../../utils/jwt';

const MAX_ROOM_PARTICIPANTS = 10;
const HOST_RECONNECT_GRACE_MS = 25000;
const SYNC_HEARTBEAT_INTERVAL_MS = 4000;

export interface JamTrackPayload {
  id: string;
  title: string;
  artist: string;
  album?: string;
  durationMs: number;
  coverUrl: string;
  streamUrl: string;
  source: string;
  channelId?: string;
  channelTitle?: string;
}

export interface JamParticipantEntry {
  userId: string;
  socketId: string;
  name: string;
  avatarUrl: string;
  isHost: boolean;
  isOnline: boolean;
  latencyMs: number;
  joinedAtMs: number;
}

export interface JamQueueEntry {
  track: JamTrackPayload;
  addedBy: string;
  addedByUserId: string;
  upvotes: number;
  upvotedByIds: string[];
}

export interface JamChatEntry {
  id: string;
  senderId: string;
  senderName: string;
  avatarUrl: string;
  message: string;
  sentAt: string;
}

interface LiveJamRoom {
  roomCode: string;
  roomName: string;
  hostUserId: string;
  createdAtMs: number;
  isClosed: boolean;
  participants: Map<string, JamParticipantEntry>;
  queue: JamQueueEntry[];
  chatMessages: JamChatEntry[];
  currentTrack: JamTrackPayload | null;
  isPlaying: boolean;
  basePositionMs: number;
  updatedAtServerMs: number;
  hostDisconnectTimer?: NodeJS.Timeout;
}

const activeRooms = new Map<string, LiveJamRoom>();

function generateUniqueRoomCode(): string {
  const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  for (let attempt = 0; attempt < 25; attempt++) {
    let suffix = '';
    const bytes = crypto.randomBytes(4);
    for (let i = 0; i < 4; i++) {
      suffix += alphabet[bytes[i] % alphabet.length];
    }
    const code = `JAM-${suffix}`;
    if (!activeRooms.has(code)) {
      return code;
    }
  }
  return `JAM-${Date.now().toString(36).slice(-4).toUpperCase()}`;
}

function computeAuthoritativePositionMs(room: LiveJamRoom, nowMs: number): number {
  if (!room.isPlaying || !room.currentTrack) {
    return Math.max(0, room.basePositionMs);
  }
  const elapsed = Math.max(0, nowMs - room.updatedAtServerMs);
  const raw = room.basePositionMs + elapsed;
  if (room.currentTrack.durationMs > 0) {
    return Math.min(raw, room.currentTrack.durationMs);
  }
  return raw;
}

function serializeRoomState(room: LiveJamRoom) {
  const nowMs = Date.now();
  const computedPos = computeAuthoritativePositionMs(room, nowMs);
  return {
    roomCode: room.roomCode,
    roomName: room.roomName,
    hostUserId: room.hostUserId,
    maxParticipants: MAX_ROOM_PARTICIPANTS,
    participants: Array.from(room.participants.values()).map((p) => ({
      id: p.userId,
      name: p.name,
      avatarUrl: p.avatarUrl,
      isHost: p.userId === room.hostUserId,
      isOnline: p.isOnline,
      latencyMs: p.latencyMs,
    })),
    sharedQueue: room.queue,
    chatMessages: room.chatMessages.slice(-40),
    playback: {
      currentTrack: room.currentTrack,
      isPlaying: room.isPlaying,
      basePositionMs: computedPos,
      updatedAtServerMs: nowMs,
      serverNowMs: nowMs,
    },
  };
}

export function initJamSocketServer(httpServer: HttpServer): Server {
  const io = new Server(httpServer, {
    cors: { origin: '*' },
    transports: ['websocket', 'polling'],
  });

  // Authenticate every Socket.IO connection using JWT access token
  io.use(async (socket, next) => {
    try {
      const rawToken =
        socket.handshake.auth?.token ||
        (typeof socket.handshake.headers.authorization === 'string'
          ? socket.handshake.headers.authorization.replace(/^Bearer\s+/i, '')
          : '');
      if (!rawToken) {
        return next(new Error('AUTH_REQUIRED'));
      }
      const payload = verifyAccessToken(String(rawToken));
      socket.data.userId = payload.sub;
      socket.data.email = payload.email;
      socket.data.userName =
        String(socket.handshake.auth?.name || '').trim() ||
        payload.email.split('@')[0];
      socket.data.avatarUrl = String(
        socket.handshake.auth?.avatarUrl || ''
      ).trim();
      next();
    } catch {
      next(new Error('INVALID_OR_EXPIRED_TOKEN'));
    }
  });

  // Periodic server-authoritative sync tick for drift correction
  const heartbeat = setInterval(() => {
    const nowMs = Date.now();
    for (const room of activeRooms.values()) {
      if (room.isClosed || room.participants.size === 0) continue;
      io.to(room.roomCode).emit('jam:playback_sync', {
        roomCode: room.roomCode,
        currentTrack: room.currentTrack,
        isPlaying: room.isPlaying,
        basePositionMs: computeAuthoritativePositionMs(room, nowMs),
        updatedAtServerMs: nowMs,
        serverNowMs: nowMs,
      });
    }
  }, SYNC_HEARTBEAT_INTERVAL_MS);

  httpServer.on('close', () => clearInterval(heartbeat));

  io.on('connection', (socket: Socket) => {
    const userId: string = socket.data.userId;

    // 1. RTT Clock calibration ping/pong
    socket.on('jam:ping', (payload: { clientSentMs?: number }, ack?: Function) => {
      const nowMs = Date.now();
      const response = {
        clientSentMs: Number(payload?.clientSentMs ?? nowMs),
        serverNowMs: nowMs,
      };
      if (typeof ack === 'function') {
        ack(response);
      } else {
        socket.emit('jam:pong', response);
      }
    });

    // 2. Update measured client RTT latency
    socket.on('jam:report_latency', (payload: { roomCode?: string; latencyMs?: number }) => {
      const code = String(payload?.roomCode || '').toUpperCase();
      const room = activeRooms.get(code);
      if (!room) return;
      const member = room.participants.get(userId);
      if (member) {
        member.latencyMs = Math.max(1, Math.min(999, Math.round(Number(payload?.latencyMs ?? 15))));
      }
    });

    // 3. Create Room (max 10 participants, host controls playback)
    socket.on(
      'jam:create_room',
      async (
        payload: {
          roomName?: string;
          name?: string;
          avatarUrl?: string;
          initialTrack?: JamTrackPayload | null;
          initialPositionMs?: number;
          isPlaying?: boolean;
        },
        ack?: Function
      ) => {
        leaveAllSocketRooms(io, socket, userId);

        const roomCode = generateUniqueRoomCode();
        const hostName =
          String(payload?.name || socket.data.userName || 'Host').trim() || 'Host';
        const roomName =
          String(payload?.roomName || `${hostName}'s Jam`).trim() ||
          `${hostName}'s Jam`;
        const nowMs = Date.now();

        const initialTrack = payload?.initialTrack ?? null;
        const room: LiveJamRoom = {
          roomCode,
          roomName,
          hostUserId: userId,
          createdAtMs: nowMs,
          isClosed: false,
          participants: new Map(),
          queue: initialTrack
            ? [
                {
                  track: initialTrack,
                  addedBy: hostName,
                  addedByUserId: userId,
                  upvotes: 1,
                  upvotedByIds: [userId],
                },
              ]
            : [],
          chatMessages: [],
          currentTrack: initialTrack,
          isPlaying: Boolean(payload?.isPlaying ?? false),
          basePositionMs: Math.max(0, Number(payload?.initialPositionMs ?? 0)),
          updatedAtServerMs: nowMs,
        };

        room.participants.set(userId, {
          userId,
          socketId: socket.id,
          name: hostName,
          avatarUrl: String(payload?.avatarUrl || socket.data.avatarUrl || ''),
          isHost: true,
          isOnline: true,
          latencyMs: 8,
          joinedAtMs: nowMs,
        });

        activeRooms.set(roomCode, room);
        socket.join(roomCode);
        socket.data.activeRoomCode = roomCode;

        // Persist Jam room creation in DB (non-blocking)
        prisma.jamRoomSession
          .upsert({
            where: { roomCode },
            create: {
              roomCode,
              roomName,
              hostUserId: userId,
              isActive: true,
              maxParticipants: MAX_ROOM_PARTICIPANTS,
              participantCount: 1,
              lastTrackJson: initialTrack ? JSON.stringify(initialTrack) : null,
            },
            update: { isActive: true, participantCount: 1 },
          })
          .catch(() => {});

        const snapshot = serializeRoomState(room);
        socket.emit('jam:room_state', snapshot);
        if (typeof ack === 'function') {
          ack({ ok: true, room: snapshot });
        }
      }
    );

    // 4. Join Room with validation (code, active, capacity <= 10, duplicate prevention)
    socket.on(
      'jam:join_room',
      (
        payload: {
          roomCode?: string;
          name?: string;
          avatarUrl?: string;
        },
        ack?: Function
      ) => {
        const rawCode = String(payload?.roomCode || '').trim().toUpperCase();
        if (!rawCode || rawCode.length < 4) {
          const err = {
            ok: false,
            code: 'INVALID_CODE',
            message: 'Please enter a valid room code (e.g. JAM-7K9P).',
          };
          if (typeof ack === 'function') ack(err);
          else socket.emit('jam:error', err);
          return;
        }

        const normalizedCode = rawCode.startsWith('JAM-')
          ? rawCode
          : `JAM-${rawCode.replace(/^JAM/i, '')}`;
        const room = activeRooms.get(rawCode) ?? activeRooms.get(normalizedCode);

        if (!room || room.isClosed) {
          const err = {
            ok: false,
            code: 'ROOM_NOT_FOUND',
            message: 'Room not found or has already ended.',
          };
          if (typeof ack === 'function') ack(err);
          else socket.emit('jam:error', err);
          return;
        }

        const existingParticipant = room.participants.get(userId);
        if (!existingParticipant && room.participants.size >= MAX_ROOM_PARTICIPANTS) {
          const err = {
            ok: false,
            code: 'ROOM_FULL',
            message: `This room is full (maximum ${MAX_ROOM_PARTICIPANTS} participants).`,
          };
          if (typeof ack === 'function') ack(err);
          else socket.emit('jam:error', err);
          return;
        }

        // Disconnect previous duplicate socket for this same user if rejoining
        if (existingParticipant && existingParticipant.socketId !== socket.id) {
          const prevSocket = io.sockets.sockets.get(existingParticipant.socketId);
          if (prevSocket) {
            prevSocket.leave(room.roomCode);
            prevSocket.emit('jam:session_replaced', {
              message: 'You joined this Jam room from another session.',
            });
          }
        } else {
          leaveAllSocketRooms(io, socket, userId, room.roomCode);
        }

        // Cancel host disconnect timer if host reconnected!
        if (userId === room.hostUserId && room.hostDisconnectTimer) {
          clearTimeout(room.hostDisconnectTimer);
          room.hostDisconnectTimer = undefined;
        }

        const displayName =
          String(payload?.name || socket.data.userName || 'Listener').trim() ||
          'Listener';

        room.participants.set(userId, {
          userId,
          socketId: socket.id,
          name: displayName,
          avatarUrl: String(payload?.avatarUrl || socket.data.avatarUrl || ''),
          isHost: userId === room.hostUserId,
          isOnline: true,
          latencyMs: existingParticipant?.latencyMs ?? 14,
          joinedAtMs: existingParticipant?.joinedAtMs ?? Date.now(),
        });

        socket.join(room.roomCode);
        socket.data.activeRoomCode = room.roomCode;

        prisma.jamRoomSession
          .update({
            where: { roomCode: room.roomCode },
            data: { participantCount: room.participants.size },
          })
          .catch(() => {});

        const snapshot = serializeRoomState(room);
        io.to(room.roomCode).emit('jam:room_state', snapshot);
        if (typeof ack === 'function') {
          ack({ ok: true, room: snapshot });
        }
      }
    );

    // 5. Host-only playback control (play, pause, seek, track change)
    socket.on(
      'jam:host_sync',
      (
        payload: {
          roomCode?: string;
          currentTrack?: JamTrackPayload | null;
          isPlaying?: boolean;
          positionMs?: number;
        },
        ack?: Function
      ) => {
        const code = String(
          payload?.roomCode || socket.data.activeRoomCode || ''
        ).toUpperCase();
        const room = activeRooms.get(code);
        if (!room || room.isClosed) return;

        if (room.hostUserId !== userId) {
          const err = {
            ok: false,
            code: 'HOST_ONLY',
            message: 'Only the room host can control playback.',
          };
          if (typeof ack === 'function') ack(err);
          else socket.emit('jam:error', err);
          return;
        }

        const nowMs = Date.now();
        if (payload?.currentTrack !== undefined) {
          room.currentTrack = payload.currentTrack;
          // Ensure currentTrack is also in shared queue
          if (
            payload.currentTrack &&
            !room.queue.some((q) => q.track.id === payload.currentTrack!.id)
          ) {
            const hostEntry = room.participants.get(userId);
            room.queue.unshift({
              track: payload.currentTrack,
              addedBy: hostEntry?.name ?? 'Host',
              addedByUserId: userId,
              upvotes: 1,
              upvotedByIds: [userId],
            });
          }
        }
        if (typeof payload?.isPlaying === 'boolean') {
          room.isPlaying = payload.isPlaying;
        }
        if (typeof payload?.positionMs === 'number') {
          room.basePositionMs = Math.max(0, Math.round(payload.positionMs));
        } else {
          room.basePositionMs = computeAuthoritativePositionMs(room, nowMs);
        }
        room.updatedAtServerMs = nowMs;

        if (room.currentTrack) {
          prisma.jamRoomSession
            .update({
              where: { roomCode: room.roomCode },
              data: { lastTrackJson: JSON.stringify(room.currentTrack) },
            })
            .catch(() => {});
        }

        io.to(room.roomCode).emit('jam:playback_sync', {
          roomCode: room.roomCode,
          currentTrack: room.currentTrack,
          isPlaying: room.isPlaying,
          basePositionMs: room.basePositionMs,
          updatedAtServerMs: nowMs,
          serverNowMs: nowMs,
          sharedQueue: room.queue,
        });

        if (typeof ack === 'function') ack({ ok: true, serverNowMs: nowMs });
      }
    );

    // 6. Add song to shared queue (any room member)
    socket.on(
      'jam:queue_add',
      (payload: { roomCode?: string; track?: JamTrackPayload }, ack?: Function) => {
        const code = String(
          payload?.roomCode || socket.data.activeRoomCode || ''
        ).toUpperCase();
        const room = activeRooms.get(code);
        if (!room || room.isClosed || !room.participants.has(userId)) return;
        const track = payload?.track;
        if (!track || !track.id) return;

        const member = room.participants.get(userId)!;
        const existing = room.queue.find((q) => q.track.id === track.id);
        if (existing) {
          if (!existing.upvotedByIds.includes(userId)) {
            existing.upvotedByIds.push(userId);
            existing.upvotes = existing.upvotedByIds.length;
          }
        } else {
          room.queue.push({
            track,
            addedBy: member.name,
            addedByUserId: userId,
            upvotes: 1,
            upvotedByIds: [userId],
          });
        }

        // If nothing is playing yet and host added or room was empty, set currentTrack
        if (!room.currentTrack) {
          room.currentTrack = track;
          room.basePositionMs = 0;
          room.updatedAtServerMs = Date.now();
        }

        sortRoomQueue(room);
        io.to(room.roomCode).emit('jam:queue_updated', {
          roomCode: room.roomCode,
          sharedQueue: room.queue,
          currentTrack: room.currentTrack,
        });
        if (typeof ack === 'function') ack({ ok: true });
      }
    );

    // 7. Upvote song in shared queue
    socket.on(
      'jam:queue_upvote',
      (payload: { roomCode?: string; trackId?: string }) => {
        const code = String(
          payload?.roomCode || socket.data.activeRoomCode || ''
        ).toUpperCase();
        const room = activeRooms.get(code);
        if (!room || room.isClosed || !room.participants.has(userId)) return;

        const target = room.queue.find((q) => q.track.id === payload?.trackId);
        if (!target) return;
        if (!target.upvotedByIds.includes(userId)) {
          target.upvotedByIds.push(userId);
          target.upvotes = target.upvotedByIds.length;
          sortRoomQueue(room);
          io.to(room.roomCode).emit('jam:queue_updated', {
            roomCode: room.roomCode,
            sharedQueue: room.queue,
          });
        }
      }
    );

    // 8. Remove song from shared queue (host or original adder)
    socket.on(
      'jam:queue_remove',
      (payload: { roomCode?: string; trackId?: string }) => {
        const code = String(
          payload?.roomCode || socket.data.activeRoomCode || ''
        ).toUpperCase();
        const room = activeRooms.get(code);
        if (!room || room.isClosed || !room.participants.has(userId)) return;

        const idx = room.queue.findIndex((q) => q.track.id === payload?.trackId);
        if (idx === -1) return;
        if (
          room.hostUserId !== userId &&
          room.queue[idx].addedByUserId !== userId
        ) {
          return;
        }
        room.queue.splice(idx, 1);
        io.to(room.roomCode).emit('jam:queue_updated', {
          roomCode: room.roomCode,
          sharedQueue: room.queue,
        });
      }
    );

    // 9. Chat & Emoji Reactions
    socket.on('jam:chat', (payload: { roomCode?: string; message?: string }) => {
      const code = String(
        payload?.roomCode || socket.data.activeRoomCode || ''
      ).toUpperCase();
      const room = activeRooms.get(code);
      if (!room || room.isClosed || !room.participants.has(userId)) return;
      const text = String(payload?.message || '').trim();
      if (!text) return;

      const sender = room.participants.get(userId)!;
      const msg: JamChatEntry = {
        id: `msg_${Date.now()}_${Math.random().toString(36).slice(2, 6)}`,
        senderId: userId,
        senderName: sender.name,
        avatarUrl: sender.avatarUrl,
        message: text.slice(0, 400),
        sentAt: new Date().toISOString(),
      };
      room.chatMessages.push(msg);
      if (room.chatMessages.length > 60) {
        room.chatMessages.splice(0, room.chatMessages.length - 60);
      }
      io.to(room.roomCode).emit('jam:chat_message', msg);
    });

    socket.on('jam:reaction', (payload: { roomCode?: string; emoji?: string }) => {
      const code = String(
        payload?.roomCode || socket.data.activeRoomCode || ''
      ).toUpperCase();
      const room = activeRooms.get(code);
      if (!room || room.isClosed || !room.participants.has(userId)) return;
      const emoji = String(payload?.emoji || '').trim();
      if (!emoji) return;
      const sender = room.participants.get(userId)!;
      io.to(room.roomCode).emit('jam:reaction_burst', {
        emoji,
        senderId: userId,
        senderName: sender.name,
        sentAtMs: Date.now(),
      });
    });

    // 10. Explicit Leave Room or Close Room (host)
    socket.on('jam:leave_room', (payload: { roomCode?: string }, ack?: Function) => {
      const code = String(
        payload?.roomCode || socket.data.activeRoomCode || ''
      ).toUpperCase();
      handleExplicitLeave(io, socket, userId, code, false);
      if (typeof ack === 'function') ack({ ok: true });
    });

    socket.on('jam:close_room', (payload: { roomCode?: string }, ack?: Function) => {
      const code = String(
        payload?.roomCode || socket.data.activeRoomCode || ''
      ).toUpperCase();
      const room = activeRooms.get(code);
      if (room && room.hostUserId === userId) {
        closeRoomPermanently(io, room, 'Host closed the Jamming room.');
      }
      if (typeof ack === 'function') ack({ ok: true });
    });

    // 11. Handle sudden network disconnect (with host reconnect grace window!)
    socket.on('disconnect', () => {
      const code = String(socket.data.activeRoomCode || '').toUpperCase();
      if (!code) return;
      const room = activeRooms.get(code);
      if (!room || room.isClosed) return;
      const member = room.participants.get(userId);
      if (!member || member.socketId !== socket.id) return;

      if (userId === room.hostUserId) {
        member.isOnline = false;
        room.basePositionMs = computeAuthoritativePositionMs(room, Date.now());
        room.isPlaying = false;
        room.updatedAtServerMs = Date.now();

        io.to(room.roomCode).emit('jam:host_status', {
          isOnline: false,
          message: 'Host disconnected — waiting 25s for reconnection...',
        });
        io.to(room.roomCode).emit('jam:room_state', serializeRoomState(room));

        room.hostDisconnectTimer = setTimeout(() => {
          const current = activeRooms.get(code);
          const hostNow = current?.participants.get(userId);
          if (current && (!hostNow || !hostNow.isOnline)) {
            closeRoomPermanently(
              io,
              current,
              'Room closed because the host disconnected.'
            );
          }
        }, HOST_RECONNECT_GRACE_MS);
      } else {
        room.participants.delete(userId);
        io.to(room.roomCode).emit('jam:room_state', serializeRoomState(room));
      }
    });
  });

  return io;
}

function sortRoomQueue(room: LiveJamRoom): void {
  const activeId = room.currentTrack?.id;
  const activeItems = room.queue.filter((q) => q.track.id === activeId);
  const rest = room.queue
    .filter((q) => q.track.id !== activeId)
    .sort((a, b) => b.upvotes - a.upvotes);
  room.queue = [...activeItems, ...rest];
}

function leaveAllSocketRooms(
  io: Server,
  socket: Socket,
  userId: string,
  exceptRoomCode?: string
): void {
  for (const [code, room] of activeRooms.entries()) {
    if (code === exceptRoomCode) continue;
    if (room.participants.has(userId)) {
      handleExplicitLeave(io, socket, userId, code, false);
    }
  }
}

function handleExplicitLeave(
  io: Server,
  socket: Socket,
  userId: string,
  roomCode: string,
  forceClose: boolean
): void {
  const room = activeRooms.get(roomCode);
  if (!room) return;
  socket.leave(roomCode);
  if (socket.data.activeRoomCode === roomCode) {
    socket.data.activeRoomCode = undefined;
  }

  if (room.hostUserId === userId || forceClose) {
    closeRoomPermanently(io, room, 'The host ended the Jamming session.');
    return;
  }

  room.participants.delete(userId);
  io.to(room.roomCode).emit('jam:room_state', serializeRoomState(room));
}

function closeRoomPermanently(
  io: Server,
  room: LiveJamRoom,
  reason: string
): void {
  if (room.isClosed) return;
  room.isClosed = true;
  if (room.hostDisconnectTimer) {
    clearTimeout(room.hostDisconnectTimer);
    room.hostDisconnectTimer = undefined;
  }
  io.to(room.roomCode).emit('jam:room_closed', {
    roomCode: room.roomCode,
    message: reason,
  });
  io.in(room.roomCode).socketsLeave(room.roomCode);
  activeRooms.delete(room.roomCode);

  prisma.jamRoomSession
    .update({
      where: { roomCode: room.roomCode },
      data: { isActive: false, endedAt: new Date() },
    })
    .catch(() => {});
}
