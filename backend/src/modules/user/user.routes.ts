import { Router } from 'express';
import { requireAuth } from '../../middleware/auth.middleware';
import { handleGetMe, handleUpdateMe } from './user.controller';

export const userRouter = Router();

// Protected user profile endpoints
userRouter.get('/me', requireAuth, handleGetMe);
userRouter.patch('/me', requireAuth, handleUpdateMe);
