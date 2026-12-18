import { NextFunction, Request, Response } from 'express';
import {
  loginUser,
  logoutUser,
  refreshUserSession,
  registerUser,
  requestPasswordReset,
  resetUserPassword,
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

export async function handleForgotPassword(
  req: Request,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    const { email = '' } = req.body ?? {};
    const result = await requestPasswordReset(String(email));
    res.status(200).json(result);
  } catch (err) {
    next(err);
  }
}

export async function handleResetPassword(
  req: Request,
  res: Response,
  next: NextFunction
): Promise<void> {
  try {
    const { email = '', resetCode = '', newPassword = '' } = req.body ?? {};
    const result = await resetUserPassword({
      email: String(email),
      resetCode: String(resetCode),
      newPassword: String(newPassword),
    });
    res.status(200).json(result);
  } catch (err) {
    next(err);
  }
}
