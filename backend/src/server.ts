import http from 'http';
import { app } from './app';
import { env } from './config/env';
import { prisma } from './config/prisma';
import { initJamSocketServer } from './modules/jam/jam.socket';

const httpServer = http.createServer(app);
initJamSocketServer(httpServer);

httpServer.listen(env.port, '0.0.0.0', () => {
  console.log(
    `QT Player Backend (REST + Socket.IO Jam) running on http://0.0.0.0:${env.port}`
  );
});

async function shutdown(signal: string): Promise<void> {
  console.log(`Received ${signal}, shutting down gracefully...`);
  httpServer.close(async () => {
    await prisma.$disconnect();
    process.exit(0);
  });
}

process.on('SIGINT', () => shutdown('SIGINT'));
process.on('SIGTERM', () => shutdown('SIGTERM'));
