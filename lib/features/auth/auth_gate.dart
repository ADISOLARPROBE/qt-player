import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/auth/auth_provider.dart';
import '../onboarding/welcome_auth_screen.dart';

/// Top-level route guard that protects authenticated screens:
/// - Shows a minimal dark loading state while restoring tokens on app launch.
/// - Renders [authenticatedChild] only when a valid user session is active.
/// - Redirects unauthenticated or expired sessions to [WelcomeAuthScreen].
class AuthGate extends ConsumerWidget {
  final Widget authenticatedChild;

  const AuthGate({
    super.key,
    required this.authenticatedChild,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authControllerProvider);

    if (authState.status == AuthStatus.initial) {
      return const Scaffold(
        backgroundColor: Color(0xFF09090C),
        body: Center(
          child: SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(
              strokeWidth: 2.4,
              color: Colors.white,
            ),
          ),
        ),
      );
    }

    if (authState.isAuthenticated) {
      return authenticatedChild;
    }

    return const WelcomeAuthScreen();
  }
}

/// Helper for pushing secondary protected routes that require an active session.
Route<T> buildProtectedRoute<T>({
  required Widget Function(BuildContext context) builder,
}) {
  return MaterialPageRoute<T>(
    builder: (context) => Consumer(
      builder: (context, ref, _) {
        final isAuthed = ref.watch(
          authControllerProvider.select((s) => s.isAuthenticated),
        );
        if (!isAuthed) {
          return const WelcomeAuthScreen();
        }
        return builder(context);
      },
    ),
  );
}
