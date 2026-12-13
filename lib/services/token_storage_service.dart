import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class TokenStorageService {
  static const String _accessTokenKey = 'access_token';
  static const String _rememberedUsernameKey = 'remembered_username';
  static const String _rememberedPasswordKey = 'remembered_password';
  static const String _deviceIdKey = 'device_id';
  static const String _notificationsEnabledKey = 'notifications_enabled';
  static const String _fcmTokenKey = 'fcm_token';

  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  // Oturum yönetimi

  Future<void> saveAccessToken(String accessToken) async {
    await _storage.write(key: _accessTokenKey, value: accessToken);
  }

  Future<String?> getAccessToken() async {
    return await _storage.read(key: _accessTokenKey);
  }

  Future<void> deleteAccessToken() async {
    await _storage.delete(key: _accessTokenKey);
  }

  // Beni hatırla

  Future<void> saveRememberedUsername(String username) async {
    await _storage.write(key: _rememberedUsernameKey, value: username);
  }

  Future<String?> getRememberedUsername() async {
    return await _storage.read(key: _rememberedUsernameKey);
  }

  Future<void> clearRememberedUsername() async {
    await _storage.delete(key: _rememberedUsernameKey);
  }

  Future<void> saveRememberedPassword(String password) async {
    await _storage.write(key: _rememberedPasswordKey, value: password);
  }

  Future<String?> getRememberedPassword() async {
    return await _storage.read(key: _rememberedPasswordKey);
  }

  Future<void> clearRememberedPassword() async {
    await _storage.delete(key: _rememberedPasswordKey);
  }

  Future<void> clearRememberedLogin() async {
    await clearRememberedUsername();
    await clearRememberedPassword();
  }

  // Cihaz kimliği

  Future<String> getOrCreateDeviceId() async {
    final existingDeviceId = await _storage.read(key: _deviceIdKey);

    if (existingDeviceId != null && existingDeviceId.isNotEmpty) {
      return existingDeviceId;
    }

    final random = Random.secure();

    final deviceId = List<int>.generate(
      32,
      (_) => random.nextInt(256),
    ).map((value) => value.toRadixString(16).padLeft(2, '0')).join();

    await _storage.write(key: _deviceIdKey, value: deviceId);

    return deviceId;
  }

  // Bildirim tercihi yönetimi

  Future<void> saveNotificationsEnabled(bool enabled) async {
    await _storage.write(
      key: _notificationsEnabledKey,
      value: enabled.toString(),
    );
  }

  Future<bool> getNotificationsEnabled() async {
    final accessToken = await getAccessToken();

    if (accessToken == null || accessToken.isEmpty) {
      return false;
    }

    final value = await _storage.read(key: _notificationsEnabledKey);

    // Eski sürümden güncelleme yapan ve oturumu açık olan
    // kullanıcıların mevcut bildirim davranışını koru.
    return value == null || value == 'true';
  }

  // FCM token yönetimi

  Future<void> saveFcmToken(String token) async {
    await _storage.write(key: _fcmTokenKey, value: token);
  }

  Future<String?> getSavedFcmToken() async {
    return await _storage.read(key: _fcmTokenKey);
  }

  Future<void> deleteSavedFcmToken() async {
    await _storage.delete(key: _fcmTokenKey);
  }
}
