import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/utils/platform_bridge.dart';
import '../../core/widgets/avatar_image.dart';
import '../../core/widgets/press_bounce.dart';
import '../../data/auth/auth_provider.dart';
import '../../data/playback/local_library_service.dart';

enum _AuthFormMode {
  welcome,
  register,
  login,
}

/// Monochrome Welcome, Registration & Login Screen connected to the JWT Auth Backend.
class WelcomeAuthScreen extends ConsumerStatefulWidget {
  const WelcomeAuthScreen({super.key});

  @override
  ConsumerState<WelcomeAuthScreen> createState() => _WelcomeAuthScreenState();
}

class _WelcomeAuthScreenState extends ConsumerState<WelcomeAuthScreen> {
  _AuthFormMode _mode = _AuthFormMode.welcome;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _emailCtrl;
  late final TextEditingController _passwordCtrl;
  String _pickedAvatarPath = '';
  bool _isPickingPhoto = false;
  bool _obscurePassword = true;
  String? _localValidationError;

  static const String _shyEmojiAscii = r'''
      . - ~ ~ ~ ~ ~ - .
    /    .-.       .-.   \
   |   / * ♥ \   / * ♥ \  |
   |  |  ● .  | |  ● .  | |
    \  \_____/   \_____/ /
     \  ////   ‿   //// /
      ' - . _ _ _ . - '
      _.-.           .-._
     (   `-->     <--'   )
      `---'         `---'
''';

  @override
  void initState() {
    super.initState();
    final lib = ref.read(libraryProvider);
    _nameCtrl = TextEditingController(
      text: lib.userDisplayName == 'Listener' ? '' : lib.userDisplayName,
    );
    _emailCtrl = TextEditingController();
    _passwordCtrl = TextEditingController();
    _pickedAvatarPath = lib.userAvatarUrl;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  void _switchMode(_AuthFormMode nextMode) {
    HapticFeedback.selectionClick();
    ref.read(authControllerProvider.notifier).clearError();
    setState(() {
      _localValidationError = null;
      _mode = nextMode;
    });
  }

  Future<void> _pickFromGallery() async {
    if (_isPickingPhoto) return;
    setState(() => _isPickingPhoto = true);
    HapticFeedback.selectionClick();
    try {
      final path = await PlatformBridge.pickProfileImage();
      if (!mounted) return;
      setState(() {
        _isPickingPhoto = false;
        if (path != null && path.isNotEmpty) {
          _pickedAvatarPath = path;
        }
      });
    } finally {
      if (mounted && _isPickingPhoto) {
        setState(() => _isPickingPhoto = false);
      }
    }
  }

  Future<void> _submitForm() async {
    final authCtrl = ref.read(authControllerProvider.notifier);
    if (ref.read(authControllerProvider).status == AuthStatus.authenticating) {
      return;
    }

    HapticFeedback.mediumImpact();
    FocusScope.of(context).unfocus();

    final name = _nameCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;
    final emailRegex = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

    if (_mode == _AuthFormMode.register && name.length < 2) {
      setState(() {
        _localValidationError = 'Please enter your name (at least 2 characters).';
      });
      return;
    }
    if (!emailRegex.hasMatch(email)) {
      setState(() {
        _localValidationError = 'Please enter a valid email address.';
      });
      return;
    }
    if (password.length < 6) {
      setState(() {
        _localValidationError = 'Password must be at least 6 characters long.';
      });
      return;
    }

    setState(() => _localValidationError = null);

    if (_mode == _AuthFormMode.register) {
      await authCtrl.register(
        name: name,
        email: email,
        password: password,
        avatarPath: _pickedAvatarPath,
      );
    } else {
      await authCtrl.login(
        email: email,
        password: password,
      );
    }
  }

  void _showServerUrlDialog(BuildContext context, String currentUrl) {
    final urlCtrl = TextEditingController(text: currentUrl);
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF14151C),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Auth Server URL',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Emulator: http://10.0.2.2:4000\nPhysical phone (Wi-Fi): http://<PC_IP>:4000',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  height: 1.4,
                  color: const Color(0xFF8A8E9E),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: urlCtrl,
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 13,
                  color: Colors.white,
                ),
                decoration: InputDecoration(
                  hintText: 'http://10.0.2.2:4000',
                  hintStyle: GoogleFonts.jetBrainsMono(
                    color: const Color(0xFF6E6E7A),
                  ),
                  filled: true,
                  fillColor: const Color(0xFF1C1D27),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: Text(
                      'Cancel',
                      style: GoogleFonts.plusJakartaSans(
                        color: const Color(0xFF8A8E9E),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  PressBounce(
                    onTap: () {
                      ref
                          .read(authControllerProvider.notifier)
                          .setApiBaseUrl(urlCtrl.text);
                      Navigator.of(ctx).pop();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'Save',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF09090C),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final isSubmitting = authState.status == AuthStatus.authenticating;
    final activeError = _localValidationError ?? authState.errorMessage;

    return Scaffold(
      backgroundColor: const Color(0xFF08080A),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(26, 16, 26, 22),
          child: Column(
            children: [
              // Top bar: QT PLAYER brand mark + right Server URL button
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'QT PLAYER',
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.8,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          color: Color(0xFFFF2D3B),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ),
                  GestureDetector(
                    onTap: () =>
                        _showServerUrlDialog(context, authState.apiBaseUrl),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFF141418),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.10),
                        ),
                      ),
                      child: const Icon(
                        Icons.dns_outlined,
                        size: 16,
                        color: Color(0xFF9EA2B3),
                      ),
                    ),
                  ),
                ],
              ),

              Expanded(
                child: Center(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 240),
                    child: _mode == _AuthFormMode.welcome
                        ? _buildWelcomeStage(activeError)
                        : _buildAuthForm(
                            context,
                            isRegister: _mode == _AuthFormMode.register,
                            isSubmitting: isSubmitting,
                            errorMessage: activeError,
                          ),
                  ),
                ),
              ),

              if (_mode == _AuthFormMode.welcome) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'Welcome',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.8,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      '.',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFFFF2D3B),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Sign in or create an account to start listening',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13.5,
                    color: const Color(0xFF7D7D87),
                  ),
                ),
                const SizedBox(height: 28),

                // White pill CTA: Create Account
                PressBounce(
                  onTap: () => _switchMode(_AuthFormMode.register),
                  child: Container(
                    width: double.infinity,
                    height: 54,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(28),
                    ),
                    child: Text(
                      'Create Account',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF050507),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Dark pill CTA: Login
                PressBounce(
                  onTap: () => _switchMode(_AuthFormMode.login),
                  child: Container(
                    width: double.infinity,
                    height: 54,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0xFF1F1F24),
                      borderRadius: BorderRadius.circular(28),
                    ),
                    child: Text(
                      'Login',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWelcomeStage(String? errorMessage) {
    return SingleChildScrollView(
      key: const ValueKey<String>('welcome_ascii'),
      physics: const BouncingScrollPhysics(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              _shyEmojiAscii,
              style: GoogleFonts.jetBrainsMono(
                fontSize: 13.5,
                height: 1.25,
                fontWeight: FontWeight.w600,
                color: Colors.white.withOpacity(0.92),
                letterSpacing: 0.4,
              ),
            ),
          ),
          if (errorMessage != null && errorMessage.isNotEmpty) ...[
            const SizedBox(height: 16),
            _buildErrorBanner(errorMessage),
          ],
        ],
      ),
    );
  }

  Widget _buildAuthForm(
    BuildContext context, {
    required bool isRegister,
    required bool isSubmitting,
    required String? errorMessage,
  }) {
    return SingleChildScrollView(
      key: ValueKey<String>(isRegister ? 'register_form' : 'login_form'),
      physics: const BouncingScrollPhysics(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              _shyEmojiAscii,
              style: GoogleFonts.jetBrainsMono(
                fontSize: 9.2,
                height: 1.15,
                fontWeight: FontWeight.w600,
                color: Colors.white.withOpacity(0.75),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            isRegister ? 'Create Account' : 'Welcome Back',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 14),

          if (isRegister) ...[
            // Gallery Profile Pic Selector
            PressBounce(
              onTap: _pickFromGallery,
              child: Stack(
                alignment: Alignment.bottomRight,
                children: [
                  Container(
                    width: 82,
                    height: 82,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFF141419),
                      border: Border.all(
                        color: Colors.white.withOpacity(0.28),
                        width: 1.5,
                      ),
                    ),
                    child: ClipOval(
                      child: AvatarImage(
                        pathOrUrl: _pickedAvatarPath,
                        size: 82,
                        iconSize: 36,
                      ),
                    ),
                  ),
                  Container(
                    width: 28,
                    height: 28,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white,
                    ),
                    child: _isPickingPhoto
                        ? const Padding(
                            padding: EdgeInsets.all(6),
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Color(0xFF09090C),
                            ),
                          )
                        : const Icon(
                            Icons.photo_library_outlined,
                            size: 15,
                            color: Color(0xFF09090C),
                          ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _pickedAvatarPath.isEmpty
                  ? 'Optional: tap to pick profile photo'
                  : 'Photo selected — tap to change',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11.5,
                color: const Color(0xFF7D7D87),
              ),
            ),
            const SizedBox(height: 16),

            _buildRoundedField(
              fieldKey: const Key('auth_name_field'),
              controller: _nameCtrl,
              hintText: 'Full Name',
              prefixIcon: Icons.person_outline_rounded,
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 12),
          ],

          _buildRoundedField(
            fieldKey: const Key('auth_email_field'),
            controller: _emailCtrl,
            hintText: 'Email Address',
            prefixIcon: Icons.alternate_email_rounded,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 12),

          _buildRoundedField(
            fieldKey: const Key('auth_password_field'),
            controller: _passwordCtrl,
            hintText: isRegister ? 'Password (min 6 chars)' : 'Password',
            prefixIcon: Icons.lock_outline_rounded,
            obscureText: _obscurePassword,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submitForm(),
            suffixIcon: IconButton(
              onPressed: () =>
                  setState(() => _obscurePassword = !_obscurePassword),
              icon: Icon(
                _obscurePassword
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 19,
                color: const Color(0xFF8A8E9E),
              ),
            ),
          ),

          if (errorMessage != null && errorMessage.isNotEmpty) ...[
            const SizedBox(height: 14),
            _buildErrorBanner(errorMessage),
          ],

          const SizedBox(height: 18),

          // Submit White Pill Button
          PressBounce(
            onTap: isSubmitting ? () {} : _submitForm,
            child: Container(
              key: const Key('auth_submit_button'),
              width: double.infinity,
              height: 54,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(28),
              ),
              child: isSubmitting
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: Color(0xFF050507),
                      ),
                    )
                  : Text(
                      isRegister ? 'Create Account' : 'Login',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF050507),
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 14),

          // Mode toggle
          GestureDetector(
            onTap: () => _switchMode(
              isRegister ? _AuthFormMode.login : _AuthFormMode.register,
            ),
            child: Text(
              isRegister
                  ? 'Already have an account? Login'
                  : "Don't have an account? Create Account",
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Colors.white.withOpacity(0.88),
              ),
            ),
          ),
          const SizedBox(height: 10),

          GestureDetector(
            onTap: () => _switchMode(_AuthFormMode.welcome),
            child: Text(
              'Back',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12.5,
                color: const Color(0xFF7D7D87),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRoundedField({
    required Key fieldKey,
    required TextEditingController controller,
    required String hintText,
    required IconData prefixIcon,
    TextInputType keyboardType = TextInputType.text,
    TextInputAction textInputAction = TextInputAction.next,
    bool obscureText = false,
    Widget? suffixIcon,
    ValueChanged<String>? onSubmitted,
  }) {
    return TextField(
      key: fieldKey,
      controller: controller,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      obscureText: obscureText,
      onSubmitted: onSubmitted,
      onChanged: (_) {
        if (_localValidationError != null) {
          setState(() => _localValidationError = null);
        }
      },
      style: GoogleFonts.plusJakartaSans(
        fontSize: 15,
        color: Colors.white,
      ),
      cursorColor: Colors.white,
      decoration: InputDecoration(
        hintText: hintText,
        hintStyle: GoogleFonts.plusJakartaSans(
          fontSize: 14,
          color: const Color(0xFF6E6E7A),
        ),
        prefixIcon: Icon(
          prefixIcon,
          size: 19,
          color: const Color(0xFF8A8E9E),
        ),
        suffixIcon: suffixIcon,
        filled: true,
        fillColor: const Color(0xFF15151B),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 20,
          vertical: 16,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(28),
          borderSide: BorderSide(
            color: Colors.white.withOpacity(0.10),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(28),
          borderSide: const BorderSide(color: Colors.white),
        ),
      ),
    );
  }

  Widget _buildErrorBanner(String message) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF2B1318),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFFF87171).withOpacity(0.45),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            size: 17,
            color: Color(0xFFF87171),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12.5,
                height: 1.35,
                color: const Color(0xFFFECACA),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
