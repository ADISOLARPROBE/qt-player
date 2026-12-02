import { NextFunction, Response } from 'express';
import { prisma } from '../../config/prisma';
import { AuthenticatedRequest } from '../../middleware/auth.middleware';
import { AppError } from '../../middleware/error.middleware';
import { toPublicUser } from '../auth/auth.service';

export async function handleGetMe(
  req: AuthenticatedRequest,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    const userId = req.user?.id;
    if (!userId) {
      throw new AppError(401, 'UNAUTHORIZED', 'Authentication required.');
    }

    const user = await prisma.user.findUnique({ where: { id: userId } });
    if (!user) {
      throw new AppError(404, 'USER_NOT_FOUND', 'User profile not found.');
    }

    res.status(200).json({ user: toPublicUser(user) });
  } catch (err) {
    next(err);
  }
}

export async function handleUpdateMe(
  req: AuthenticatedRequest,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    const userId = req.user?.id;
    if (!userId) {
      throw new AppError(401, 'UNAUTHORIZED', 'Authentication required.');
    }

    const { name, bio, avatarUrl } = req.body ?? {};
    const updateData: { name?: string; bio?: string; avatarUrl?: string } = {};

    if (typeof name === 'string' && name.trim().length >= 2) {
      updateData.name = name.trim();
    }
    if (typeof bio === 'string') {
      updateData.bio = bio.trim();
    }
    if (typeof avatarUrl === 'string') {
      updateData.avatarUrl = avatarUrl.trim();
    }

    const updated = await prisma.user.update({
      where: { id: userId },
      data: updateData,
    });

    res.status(200).json({ user: toPublicUser(updated) });
  } catch (err) {
    next(err);
  }
}
