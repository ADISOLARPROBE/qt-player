import cors from 'cors';
import express from 'express';
import { errorHandler } from './middleware/error.middleware';
import { authRouter } from './modules/auth/auth.routes';
import { syncRouter } from './modules/sync/sync.routes';
import { userRouter } from './modules/user/user.routes';

export const app = express();

app.use(cors());
app.use(express.json({ limit: '4mb' }));

app.get('/api/health', (_req, res) => {
  res.status(200).json({ status: 'ok', service: 'qt-player-backend' });
});

app.use('/api/auth', authRouter);
app.use('/api/user', userRouter);
app.use('/api/sync', syncRouter);

app.use((_req, res) => {
  res.status(404).json({ code: 'NOT_FOUND', message: 'Endpoint not found.' });
});

app.use(errorHandler);
