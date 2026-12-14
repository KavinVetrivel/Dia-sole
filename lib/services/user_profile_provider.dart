import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists and exposes the user's profile information (name, read-only email, and profile picture).
class UserProfileProvider extends ChangeNotifier {
  static const String _nameKey = 'user_profile_name';
  static const String _emailKey = 'user_profile_email';
  static const String _imagePathKey = 'user_profile_image_path';

  static const String defaultName = 'John Doe';
  static const String defaultEmail = 'j.doe@hospital.com';

  String _name = defaultName;
  String _email = defaultEmail;
  String? _profileImagePath;

  String get name => _name;
  String get email => _email;
  String? get profileImagePath => _profileImagePath;

  bool get hasProfileImage =>
      _profileImagePath != null && File(_profileImagePath!).existsSync();

  UserProfileProvider() {
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    final prefs = await SharedPreferences.getInstance();
    _name = prefs.getString(_nameKey) ?? defaultName;
    _email = prefs.getString(_emailKey) ?? defaultEmail;
    final savedPath = prefs.getString(_imagePathKey);
    if (savedPath != null && File(savedPath).existsSync()) {
      _profileImagePath = savedPath;
    } else {
      _profileImagePath = null;
    }
    notifyListeners();
  }

  /// Stores account details when a user signs up or logs in.
  Future<void> setAccountInfo({String? name, String? email}) async {
    final prefs = await SharedPreferences.getInstance();
    if (name != null && name.trim().isNotEmpty) {
      _name = name.trim();
      await prefs.setString(_nameKey, _name);
    }
    if (email != null && email.trim().isNotEmpty) {
      _email = email.trim();
      await prefs.setString(_emailKey, _email);
    }
    notifyListeners();
  }

  /// Updates the user's display name (email remains read-only).
  Future<void> updateName(String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;
    _name = trimmed;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_nameKey, _name);
    notifyListeners();
  }

  /// Copies the picked image file into app documents storage and updates the profile picture.
  Future<void> setProfileImage(String sourcePath) async {
    final sourceFile = File(sourcePath);
    if (!await sourceFile.exists()) return;

    final docsDir = await getApplicationDocumentsDirectory();
    final ext = p.extension(sourcePath).isNotEmpty
        ? p.extension(sourcePath)
        : '.jpg';
    final destPath = p.join(
      docsDir.path,
      'profile_avatar_${DateTime.now().millisecondsSinceEpoch}$ext',
    );

    await sourceFile.copy(destPath);

    // Clean up previous saved avatar file
    final oldPath = _profileImagePath;
    if (oldPath != null && oldPath != destPath) {
      final oldFile = File(oldPath);
      if (await oldFile.exists()) {
        await oldFile.delete();
      }
    }

    _profileImagePath = destPath;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_imagePathKey, destPath);
    notifyListeners();
  }

  /// Deletes the user's current profile picture.
  Future<void> deleteProfileImage() async {
    final oldPath = _profileImagePath;
    if (oldPath != null) {
      final oldFile = File(oldPath);
      if (await oldFile.exists()) {
        await oldFile.delete();
      }
    }
    _profileImagePath = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_imagePathKey);
    notifyListeners();
  }
}
