import { User } from '@prisma/client';
import { prisma } from '../../config/prisma';
import { AppError } from '../../middleware/error.middleware';
import {
  hashRefreshToken,
  signAccessToken,
  signRefreshToken,
  verifyRefreshToken,
} from '../../utils/jwt';
import { hashPassword, verifyPassword } from '../../utils/password';

export interface PublicUser {
  id: string;
  name: string;
  email: string;
  bio: string;
  avatarUrl: string;
  createdAt: Date;
}

export interface AuthResponse {
  user: PublicUser;
  accessToken: string;
  refreshToken: string;
}

export function toPublicUser(user: User): PublicUser {
  return {
    id: user.id,
    name: user.name,
    email: user.email,
    bio: user.bio,
    avatarUrl: user.avatarUrl,
    createdAt: user.createdAt,
  };
}

const EMAIL_REGEX = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

async function issueTokenPair(user: User): Promise<{
  accessToken: string;
  refreshToken: string;
}> {
  const accessToken = signAccessToken(user.id, user.email);
  const { token: refreshToken, expiresAt } = signRefreshToken(
    user.id,
    user.email
  );
  const tokenHash = hashRefreshToken(refreshToken);

  await prisma.refreshToken.create({
    data: {
      tokenHash,
      userId: user.id,
      expiresAt,
    },
  });

  return { accessToken, refreshToken };
}

export async function registerUser(params: {
  name: string;
  email: string;
  password: string;
  avatarUrl?: string;
}): Promise<AuthResponse> {
  const name = params.name.trim();
  const email = params.email.trim().toLowerCase();
  const password = params.password;

  if (name.length < 2) {
    throw new AppError(
      400,
      'VALIDATION_ERROR',
      'Name must be at least 2 characters long.'
    );
  }
  if (!EMAIL_REGEX.test(email)) {
    throw new AppError(
      400,
      'VALIDATION_ERROR',
      'Please enter a valid email address.'
    );
  }
  if (password.length < 6) {
    throw new AppError(
      400,
      'VALIDATION_ERROR',
      'Password must be at least 6 characters long.'
    );
  }

  const existing = await prisma.user.findUnique({ where: { email } });
  if (existing) {
    throw new AppError(
      409,
      'EMAIL_ALREADY_REGISTERED',
      'An account with this email already exists.'
    );
  }

  const passwordHash = await hashPassword(password);
  const user = await prisma.user.create({
    data: {
      name,
      email,
      passwordHash,
      avatarUrl: params.avatarUrl?.trim() ?? '',
    },
  });

  const { accessToken, refreshToken } = await issueTokenPair(user);
  return {
    user: toPublicUser(user),
    accessToken,
    refreshToken,
  };
}

export async function loginUser(params: {
  email: string;
  password: string;
}): Promise<AuthResponse> {
  const email = params.email.trim().toLowerCase();
  const password = params.password;

  if (!email || !password) {
    throw new AppError(
      400,
      'VALIDATION_ERROR',
      'Email and password are required.'
    );
  }

  const user = await prisma.user.findUnique({ where: { email } });
  if (!user) {
    throw new AppError(
      401,
      'INVALID_CREDENTIALS',
      'Invalid email or password.'
    );
  }

  const isMatch = await verifyPassword(password, user.passwordHash);
  if (!isMatch) {
    throw new AppError(
      401,
      'INVALID_CREDENTIALS',
      'Invalid email or password.'
    );
  }

  const { accessToken, refreshToken } = await issueTokenPair(user);
  return {
    user: toPublicUser(user),
    accessToken,
    refreshToken,
  };
}

export async function refreshUserSession(rawRefreshToken: string): Promise<{
  accessToken: string;
  refreshToken: string;
  user: PublicUser;
}> {
  if (!rawRefreshToken || rawRefreshToken.trim().length === 0) {
    throw new AppError(
      401,
      'MISSING_REFRESH_TOKEN',
      'Refresh token is required.'
    );
  }

  let payload;
  try {
    payload = verifyRefreshToken(rawRefreshToken);
  } catch {
    throw new AppError(
      401,
      'SESSION_EXPIRED',
      'Your session has expired. Please log in again.'
    );
  }

  const tokenHash = hashRefreshToken(rawRefreshToken);
  const stored = await prisma.refreshToken.findUnique({
    where: { tokenHash },
    include: { user: true },
  });

  if (
    !stored ||
    stored.revokedAt !== null ||
    stored.expiresAt.getTime() <= Date.now()
  ) {
    throw new AppError(
      401,
      'SESSION_EXPIRED',
      'Your session has expired. Please log in again.'
    );
  }

  // Rotate refresh token: revoke the old token and issue a fresh pair
  await prisma.refreshToken.update({
    where: { id: stored.id },
    data: { revokedAt: new Date() },
  });

  const { accessToken, refreshToken } = await issueTokenPair(stored.user);
  return {
    accessToken,
    refreshToken,
    user: toPublicUser(stored.user),
  };
}

export async function logoutUser(rawRefreshToken?: string): Promise<void> {
  if (!rawRefreshToken || rawRefreshToken.trim().length === 0) {
    return;
  }
  const tokenHash = hashRefreshToken(rawRefreshToken.trim());
  await prisma.refreshToken.updateMany({
    where: { tokenHash, revokedAt: null },
    data: { revokedAt: new Date() },
  });
}
