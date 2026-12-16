import 'package:flutter/foundation.dart';

@immutable
class AccountUser {
  const AccountUser({required this.id, required this.email, this.createdAt});
  final String id;
  final String email;
  final DateTime? createdAt;

  /// First letter for the avatar.
  String get initial => email.isEmpty ? '?' : email[0].toUpperCase();
}
