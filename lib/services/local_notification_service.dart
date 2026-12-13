import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'token_storage_service.dart';

class LocalNotificationService {
  static final FlutterLocalNotificationsPlugin _notificationsPlugin =
      FlutterLocalNotificationsPlugin();

  static final TokenStorageService _tokenStorageService = TokenStorageService();

  static const AndroidNotificationChannel _androidChannel =
      AndroidNotificationChannel(
        'ariza_bildirim_foreground_channel',
        'Arıza Bildirimleri',
        description: 'Uygulama açıkken gelen arıza bildirimleri',
        importance: Importance.high,
        playSound: true,
        enableVibration: true,
      );

  // Bildirim servisini başlat

  static Future<void> initialize() async {
    const androidSettings = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );

    const initializationSettings = InitializationSettings(
      android: androidSettings,
    );

    await _notificationsPlugin.initialize(settings: initializationSettings);

    final androidImplementation = _notificationsPlugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();

    await androidImplementation?.createNotificationChannel(_androidChannel);
  }

  // Uygulama açıkken bildirim göster

  static Future<void> showForegroundNotification(RemoteMessage message) async {
    final notificationsEnabled = await _tokenStorageService
        .getNotificationsEnabled();

    // Bildirimler kapalıysa veya oturum yoksa gösterme.
    if (!notificationsEnabled) {
      return;
    }

    final notification = message.notification;

    final rawTitle =
        notification?.title ?? message.data['title'] ?? 'Yeni Arıza Bildirimi';

    final rawBody =
        notification?.body ??
        message.data['body'] ??
        message.data['message'] ??
        'Yeni bir arıza bildirimi oluşturuldu.';

    final title = _capitalizeNotificationText(rawTitle);
    final body = _capitalizeNotificationText(rawBody);

    const androidDetails = AndroidNotificationDetails(
      'ariza_bildirim_foreground_channel',
      'Arıza Bildirimleri',
      channelDescription: 'Uygulama açıkken gelen arıza bildirimleri',
      importance: Importance.high,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
    );

    const notificationDetails = NotificationDetails(android: androidDetails);

    await _notificationsPlugin.show(
      id: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      title: title,
      body: body,
      notificationDetails: notificationDetails,
    );
  }

  // Gösterilmiş bildirimleri temizle

  static Future<void> cancelAllNotifications() async {
    await _notificationsPlugin.cancelAll();
  }

  // Bildirim metnini biçimlendir

  static String _capitalizeNotificationText(String value) {
    final trimmedValue = value.trim();

    if (trimmedValue.isEmpty) {
      return value;
    }

    return trimmedValue
        .split(' ')
        .map((word) {
          if (word.isEmpty) {
            return word;
          }

          return word[0].toUpperCase() + word.substring(1);
        })
        .join(' ');
  }
}
