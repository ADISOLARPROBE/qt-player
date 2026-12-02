import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// Displays a user profile avatar from either a picked local gallery file path
/// or an HTTPS network URL, falling back cleanly to a minimal placeholder icon.
class AvatarImage extends StatelessWidget {
  final String pathOrUrl;
  final double size;
  final double iconSize;

  const AvatarImage({
    super.key,
    required this.pathOrUrl,
    this.size = 40,
    this.iconSize = 20,
  });

  @override
  Widget build(BuildContext context) {
    final trimmed = pathOrUrl.trim();
    if (trimmed.isEmpty) {
      return _fallback();
    }

    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return SizedBox(
        width: size,
        height: size,
        child: CachedNetworkImage(
          imageUrl: trimmed,
          fit: BoxFit.cover,
          errorWidget: (_, __, ___) => _fallback(),
        ),
      );
    }

    final cleanPath =
        trimmed.startsWith('file://') ? trimmed.substring(7) : trimmed;
    final file = File(cleanPath);
    if (!file.existsSync()) {
      return _fallback();
    }

    return SizedBox(
      width: size,
      height: size,
      child: Image.file(
        file,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _fallback(),
      ),
    );
  }

  Widget _fallback() {
    return Container(
      width: size,
      height: size,
      color: const Color(0xFF171820),
      child: Icon(
        Icons.person_outline_rounded,
        size: iconSize,
        color: Colors.white70,
      ),
    );
  }
}
