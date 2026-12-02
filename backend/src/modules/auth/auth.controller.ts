import { NextFunction, Request, Response } from 'express';
import {
  loginUser,
  logoutUser,
  refreshUserSession,
  registerUser,
} from './auth.service';

export async function handleRegister(
  req: Request,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    const { name = '', email = '', password = '', avatarUrl = '' } = req.body ?? {};
    const result = await registerUser({
      name: String(name),
      email: String(email),
      password: String(password),
      avatarUrl: String(avatarUrl),
    });
    res.status(201).json(result);
  } catch (err) {
    next(err);
  }
}

export async function handleLogin(
  req: Request,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    const { email = '', password = '' } = req.body ?? {};
    const result = await loginUser({
      email: String(email),
      password: String(password),
    });
    res.status(200).json(result);
  } catch (err) {
    next(err);
  }
}

export async function handleRefresh(
  req: Request,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    const { refreshToken = '' } = req.body ?? {};
    const result = await refreshUserSession(String(refreshToken));
    res.status(200).json(result);
  } catch (err) {
    next(err);
  }
}

export async function handleLogout(
  req: Request,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    const { refreshToken = '' } = req.body ?? {};
    await logoutUser(String(refreshToken));
    res.status(200).json({ message: 'Logged out successfully.' });
  } catch (err) {
    next(err);
  }
}
