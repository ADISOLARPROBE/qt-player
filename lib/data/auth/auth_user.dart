import 'package:flutter/foundation.dart';

/// Represents an authenticated QT Player user returned by `/api/auth/*` and `/api/user/me`.
@immutable
class AuthUser {
  final String id;
  final String name;
  final String email;
  final String bio;
  final String avatarUrl;
  final DateTime? createdAt;

  const AuthUser({
    required this.id,
    required this.name,
    required this.email,
    this.bio = 'Music Lover',
    this.avatarUrl = '',
    this.createdAt,
  });

  factory AuthUser.fromJson(Map<String, dynamic> json) {
    return AuthUser(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Listener',
      email: json['email']?.toString() ?? '',
      bio: (json['bio']?.toString().trim().isNotEmpty ?? false)
          ? json['bio'].toString().trim()
          : 'Music Lover',
      avatarUrl: json['avatarUrl']?.toString() ?? '',
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString())
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'email': email,
      'bio': bio,
      'avatarUrl': avatarUrl,
      if (createdAt != null) 'createdAt': createdAt!.toIso8601String(),
    };
  }

  AuthUser copyWith({
    String? id,
    String? name,
    String? email,
    String? bio,
    String? avatarUrl,
    DateTime? createdAt,
  }) {
    return AuthUser(
      id: id ?? this.id,
      name: name ?? this.name,
      email: email ?? this.email,
      bio: bio ?? this.bio,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}
