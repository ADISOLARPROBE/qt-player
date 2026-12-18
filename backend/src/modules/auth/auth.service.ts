import crypto from 'crypto';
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

function hashResetCode(code: string): string {
  return crypto.createHash('sha256').update(code.trim()).digest('hex');
}

async function trySendResetEmail(email: string, resetCode: string): Promise<boolean> {
  const resendKey = process.env.RESEND_API_KEY?.trim();
  const fromEmail = process.env.RESET_EMAIL_FROM?.trim() || 'QT Player <onboarding@resend.dev>';
  if (!resendKey) return false;

  try {
    const res = await fetch('https://api.resend.com/emails', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${resendKey}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        from: fromEmail,
        to: [email],
        subject: 'QT Player — Password Reset Code',
        text: `Your QT Player password reset code is ${resetCode}. It expires in 15 minutes.`,
      }),
    });
    return res.ok;
  } catch (err) {
    console.error('[Reset Email Error]', err);
    return false;
  }
}

export async function requestPasswordReset(rawEmail: string): Promise<{
  message: string;
  emailSent: boolean;
  resetCode?: string;
}> {
  const email = rawEmail.trim().toLowerCase();
  if (!EMAIL_REGEX.test(email)) {
    throw new AppError(
      400,
      'VALIDATION_ERROR',
      'Please enter a valid email address.'
    );
  }

  const user = await prisma.user.findUnique({ where: { email } });
  if (!user) {
    return {
      message: 'If an account exists for that email, a reset code has been generated.',
      emailSent: false,
    };
  }

  // Invalidate any previous unused reset codes for this user
  await prisma.passwordResetToken.updateMany({
    where: { userId: user.id, usedAt: null },
    data: { usedAt: new Date() },
  });

  const resetCode = crypto.randomInt(100000, 1000000).toString();
  const tokenHash = hashResetCode(resetCode);
  const expiresAt = new Date(Date.now() + 15 * 60 * 1000);

  await prisma.passwordResetToken.create({
    data: {
      tokenHash,
      userId: user.id,
      expiresAt,
    },
  });

  const emailSent = await trySendResetEmail(email, resetCode);
  if (!emailSent) {
    console.log(`[Password Reset] Code for ${email}: ${resetCode} (expires in 15m)`);
    return {
      message: 'Use the 6-digit reset code below to set a new password.',
      emailSent: false,
      resetCode,
    };
  }

  return {
    message: 'A 6-digit reset code has been sent to your email.',
    emailSent: true,
  };
}

export async function resetUserPassword(params: {
  email: string;
  resetCode: string;
  newPassword: string;
}): Promise<{ message: string }> {
  const email = params.email.trim().toLowerCase();
  const resetCode = params.resetCode.trim();
  const newPassword = params.newPassword;

  if (!EMAIL_REGEX.test(email)) {
    throw new AppError(
      400,
      'VALIDATION_ERROR',
      'Please enter a valid email address.'
    );
  }
  if (!/^\d{6}$/.test(resetCode)) {
    throw new AppError(
      400,
      'VALIDATION_ERROR',
      'Please enter the 6-digit reset code.'
    );
  }
  if (newPassword.length < 6) {
    throw new AppError(
      400,
      'VALIDATION_ERROR',
      'New password must be at least 6 characters long.'
    );
  }

  const user = await prisma.user.findUnique({ where: { email } });
  if (!user) {
    throw new AppError(
      400,
      'INVALID_RESET_CODE',
      'Invalid or expired reset code.'
    );
  }

  const tokenHash = hashResetCode(resetCode);
  const record = await prisma.passwordResetToken.findFirst({
    where: {
      userId: user.id,
      tokenHash,
      usedAt: null,
      expiresAt: { gt: new Date() },
    },
  });

  if (!record) {
    throw new AppError(
      400,
      'INVALID_RESET_CODE',
      'Invalid or expired reset code.'
    );
  }

  const passwordHash = await hashPassword(newPassword);

  await prisma.$transaction([
    prisma.user.update({
      where: { id: user.id },
      data: { passwordHash },
    }),
    prisma.passwordResetToken.update({
      where: { id: record.id },
      data: { usedAt: new Date() },
    }),
    prisma.refreshToken.updateMany({
      where: { userId: user.id, revokedAt: null },
      data: { revokedAt: new Date() },
    }),
  ]);

  return { message: 'Password reset successfully. Please log in.' };
}
