import crypto from 'crypto';
import jwt, { SignOptions } from 'jsonwebtoken';
import { env } from '../config/env';

export interface TokenPayload {
  sub: string;
  email: string;
  type: 'access' | 'refresh';
  jti?: string;
}

export function signAccessToken(userId: string, email: string): string {
  const payload: TokenPayload = {
    sub: userId,
    email,
    type: 'access',
  };
  const options: SignOptions = {
    expiresIn: env.jwtAccessExpiresIn as SignOptions['expiresIn'],
  };
  return jwt.sign(payload, env.jwtAccessSecret, options);
}

export function signRefreshToken(userId: string, email: string): {
  token: string;
  expiresAt: Date;
} {
  const jti = crypto.randomUUID();
  const payload: TokenPayload = {
    sub: userId,
    email,
    type: 'refresh',
    jti,
  };
  const days = Math.max(1, env.jwtRefreshExpiresDays);
  const expiresAt = new Date(Date.now() + days * 24 * 60 * 60 * 1000);
  const options: SignOptions = {
    expiresIn: `${days}d` as SignOptions['expiresIn'],
  };
  const token = jwt.sign(payload, env.jwtRefreshSecret, options);
  return { token, expiresAt };
}

export function verifyAccessToken(token: string): TokenPayload {
  const decoded = jwt.verify(token, env.jwtAccessSecret) as TokenPayload;
  if (decoded.type !== 'access') {
    throw new Error('Invalid token type');
  }
  return decoded;
}

export function verifyRefreshToken(token: string): TokenPayload {
  const decoded = jwt.verify(token, env.jwtRefreshSecret) as TokenPayload;
  if (decoded.type !== 'refresh') {
    throw new Error('Invalid token type');
  }
  return decoded;
}

export function hashRefreshToken(rawToken: string): string {
  return crypto.createHash('sha256').update(rawToken).digest('hex');
}
