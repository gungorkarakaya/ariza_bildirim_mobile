import 'package:firebase_messaging/firebase_messaging.dart';

import 'device_token_service.dart';
import 'token_storage_service.dart';

class FcmService {
  final FirebaseMessaging _firebaseMessaging = FirebaseMessaging.instance;

  final TokenStorageService _tokenStorageService = TokenStorageService();

  final DeviceTokenService _deviceTokenService = DeviceTokenService();

  static const Duration _firebaseTimeout = Duration(seconds: 15);

  // FCM token alma

  Future<String?> getFcmToken() async {
    await _firebaseMessaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );

    final token = await _firebaseMessaging.getToken().timeout(_firebaseTimeout);

    return token;
  }

  // Bildirim durumunu kontrol etme

  Future<bool> areNotificationsEnabled() async {
    return await _tokenStorageService.getNotificationsEnabled();
  }

  // Bildirimleri etkinleştirme

  Future<void> enableNotifications({required String accessToken}) async {
    try {
      await _firebaseMessaging
          .setAutoInitEnabled(true)
          .timeout(_firebaseTimeout);

      final fcmToken = await getFcmToken();

      if (fcmToken == null || fcmToken.isEmpty) {
        throw Exception('FCM token alınamadı.');
      }

      await _tokenStorageService.saveFcmToken(fcmToken);

      final deviceId = await _tokenStorageService.getOrCreateDeviceId();

      await _deviceTokenService.registerDeviceToken(
        accessToken: accessToken,
        fcmToken: fcmToken,
        deviceId: deviceId,
      );

      await _tokenStorageService.saveNotificationsEnabled(true);
    } catch (_) {
      // Etkinleştirme başarısızsa kapalı duruma dön.
      try {
        await disableNotifications(accessToken: accessToken);
      } catch (_) {
        // Kapatma hatası başlangıçtaki hatayı gizlemesin.
      }

      rethrow;
    }
  }

  // Bildirimleri devre dışı bırakma

  Future<void> disableNotifications({String? accessToken}) async {
    // Kullanıcının tercihini kalıcı olarak kaydet.
    await _tokenStorageService.saveNotificationsEnabled(false);

    final savedFcmToken = await _tokenStorageService.getSavedFcmToken();

    final currentAccessToken =
        accessToken ?? await _tokenStorageService.getAccessToken();

    // Öncelikle otomatik token üretimini durdur.
    await _firebaseMessaging
        .setAutoInitEnabled(false)
        .timeout(_firebaseTimeout);

    // Backend kaydını pasifleştirmeyi dene.
    if (currentAccessToken != null &&
        currentAccessToken.isNotEmpty &&
        savedFcmToken != null &&
        savedFcmToken.isNotEmpty) {
      try {
        await _deviceTokenService.unregisterDeviceToken(
          accessToken: currentAccessToken,
          fcmToken: savedFcmToken,
        );
      } catch (_) {
        // Kurum ağı dışında backend'e ulaşılamaması
        // Firebase token silme işlemini engellemez.
      }
    }

    // Firebase üzerindeki mevcut token'ı sil.
    // Bu işlem için kurum ağı değil, internet gerekir.
    await _firebaseMessaging.deleteToken().timeout(_firebaseTimeout);

    await _tokenStorageService.deleteSavedFcmToken();
  }

  // Uygulama açılışında bildirim tercihini uygula.

  Future<void> synchronizeNotificationState() async {
    final isEnabled = await areNotificationsEnabled();

    if (!isEnabled) {
      await disableNotifications();
    }
  }
}
