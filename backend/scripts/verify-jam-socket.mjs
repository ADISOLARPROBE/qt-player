import assert from 'node:assert/strict';
import http from 'node:http';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { io: ioClient } = require('socket.io-client');
const { initJamSocketServer } = require('../dist/modules/jam/jam.socket.js');
const { signAccessToken } = require('../dist/utils/jwt.js');

function connectClient(baseUrl, token, name) {
  return new Promise((resolve, reject) => {
    const sock = ioClient(baseUrl, {
      transports: ['websocket'],
      auth: { token, name },
      reconnection: false,
      timeout: 5000,
    });
    sock.once('connect', () => resolve(sock));
    sock.once('connect_error', (err) => {
      sock.close();
      reject(err);
    });
  });
}

function emitAck(sock, event, payload) {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error(`Ack timeout for ${event}`)), 5000);
    sock.emit(event, payload, (res) => {
      clearTimeout(timer);
      resolve(res);
    });
  });
}

function waitForEvent(sock, event, predicate = () => true) {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      sock.off(event, handler);
      reject(new Error(`Event timeout waiting for ${event}`));
    }, 5000);
    function handler(data) {
      if (predicate(data)) {
        clearTimeout(timer);
        sock.off(event, handler);
        resolve(data);
      }
    }
    sock.on(event, handler);
  });
}

async function run() {
  const server = http.createServer((_req, res) => {
    res.writeHead(200);
    res.end('ok');
  });
  initJamSocketServer(server);

  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const addr = server.address();
  const baseUrl = `http://127.0.0.1:${addr.port}`;
  const clientsToClose = [];

  try {
    // 1. Reject invalid token
    let authRejected = false;
    try {
      await connectClient(baseUrl, 'invalid.jwt.token', 'BadUser');
    } catch (e) {
      authRejected = String(e?.message || e).includes('INVALID_OR_EXPIRED_TOKEN');
    }
    assert.equal(authRejected, true, 'Invalid JWT must be rejected');

    // 2. Host connects and creates room
    const hostToken = signAccessToken('user_host', 'host@test.local');
    const host = await connectClient(baseUrl, hostToken, 'Host DJ');
    clientsToClose.push(host);

    const t0 = Date.now();
    const pong = await emitAck(host, 'jam:ping', { clientSentMs: t0 });
    assert.equal(pong.clientSentMs, t0);
    assert.equal(typeof pong.serverNowMs, 'number');

    const initialTrack = {
      id: 'ytm:track:abc123',
      title: 'Midnight Echo',
      artist: 'Arijit',
      album: 'Single',
      durationMs: 210000,
      coverUrl: '',
      streamUrl: 'ytm:track:abc123',
      source: 'youtube',
    };

    const createRes = await emitAck(host, 'jam:create_room', {
      roomName: 'Night Vibes',
      name: 'Host DJ',
      initialTrack,
      initialPositionMs: 12000,
      isPlaying: false,
    });
    assert.equal(createRes.ok, true);
    const roomCode = createRes.room.roomCode;
    assert.match(roomCode, /^JAM-[A-Z0-9]{4}$/);
    assert.equal(createRes.room.maxParticipants, 10);

    // 3. Invalid room code rejected cleanly
    const guest1Token = signAccessToken('user_g1', 'g1@test.local');
    const guest1 = await connectClient(baseUrl, guest1Token, 'Guest One');
    clientsToClose.push(guest1);

    const invalidJoin = await emitAck(guest1, 'jam:join_room', {
      roomCode: 'JAM-0000',
      name: 'Guest One',
    });
    assert.equal(invalidJoin.ok, false);
    assert.equal(invalidJoin.code, 'ROOM_NOT_FOUND');

    // 4. Guest 1 joins valid room
    const hostSeesJoin = waitForEvent(
      host,
      'jam:room_state',
      (snap) => snap.participants?.length === 2
    );
    const joinRes = await emitAck(guest1, 'jam:join_room', {
      roomCode,
      name: 'Guest One',
    });
    assert.equal(joinRes.ok, true);
    assert.equal(joinRes.room.participants.length, 2);
    await hostSeesJoin;

    // 5. Guest playback control rejected
    const forbiddenSync = await emitAck(guest1, 'jam:host_sync', {
      roomCode,
      isPlaying: true,
      positionMs: 50000,
    });
    assert.equal(forbiddenSync.ok, false);
    assert.equal(forbiddenSync.code, 'HOST_ONLY');

    // 6. Host playback sync received by guest
    const guestReceivesSync = waitForEvent(
      guest1,
      'jam:playback_sync',
      (p) => p.isPlaying === true && p.basePositionMs >= 45000
    );
    const hostSyncAck = await emitAck(host, 'jam:host_sync', {
      roomCode,
      currentTrack: initialTrack,
      isPlaying: true,
      positionMs: 45000,
    });
    assert.equal(hostSyncAck.ok, true);
    const syncedPayload = await guestReceivesSync;
    assert.equal(syncedPayload.currentTrack.id, 'ytm:track:abc123');

    // 7. Queue add + upvote + chat + reaction
    const queueTrack = {
      ...initialTrack,
      id: 'ytm:track:xyz789',
      title: 'Sunrise Beat',
    };
    const hostSeesQueue = waitForEvent(
      host,
      'jam:queue_updated',
      (q) => q.sharedQueue?.some((item) => item.track.id === 'ytm:track:xyz789')
    );
    guest1.emit('jam:queue_add', { roomCode, track: queueTrack });
    await hostSeesQueue;

    const hostSeesChat = waitForEvent(
      host,
      'jam:chat_message',
      (m) => m.message === 'Great track!'
    );
    guest1.emit('jam:chat', { roomCode, message: 'Great track!' });
    await hostSeesChat;

    const hostSeesBurst = waitForEvent(
      host,
      'jam:reaction_burst',
      (r) => r.emoji === '🔥'
    );
    guest1.emit('jam:reaction', { roomCode, emoji: '🔥' });
    await hostSeesBurst;

    // 8. Enforce max 10 participant cap (add 8 more -> total 10, 11th rejected)
    for (let i = 2; i <= 9; i++) {
      const tok = signAccessToken(`user_g${i}`, `g${i}@test.local`);
      const g = await connectClient(baseUrl, tok, `Guest ${i}`);
      clientsToClose.push(g);
      const r = await emitAck(g, 'jam:join_room', { roomCode, name: `Guest ${i}` });
      assert.equal(r.ok, true, `Guest ${i} should fit within cap of 10`);
    }

    const overflowTok = signAccessToken('user_g10', 'g10@test.local');
    const overflowGuest = await connectClient(baseUrl, overflowTok, 'Overflow');
    clientsToClose.push(overflowGuest);
    const fullRes = await emitAck(overflowGuest, 'jam:join_room', {
      roomCode,
      name: 'Overflow',
    });
    assert.equal(fullRes.ok, false);
    assert.equal(fullRes.code, 'ROOM_FULL');

    // 9. Host closes room cleanly
    const guestClosed = waitForEvent(guest1, 'jam:room_closed');
    const closeAck = await emitAck(host, 'jam:close_room', { roomCode });
    assert.equal(closeAck.ok, true);
    await guestClosed;

    console.log('ALL SOCKET.IO JAM INTEGRATION ASSERTIONS PASSED (9/9)');
  } finally {
    for (const c of clientsToClose) {
      c.close();
    }
    await new Promise((resolve) => server.close(resolve));
  }
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
