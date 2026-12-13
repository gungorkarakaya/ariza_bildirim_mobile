import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'core/network/dev_http_overrides.dart';
import 'firebase_options.dart';
import 'screens/splash_screen.dart';
import 'services/fcm_service.dart';
import 'services/local_notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (kDebugMode) {
    HttpOverrides.global = DevHttpOverrides();
  }

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  await LocalNotificationService.initialize();

  runApp(const ArizaBildirimMobileApp());
}

class ArizaBildirimMobileApp extends StatefulWidget {
  const ArizaBildirimMobileApp({super.key});

  @override
  State<ArizaBildirimMobileApp> createState() => _ArizaBildirimMobileAppState();
}

class _ArizaBildirimMobileAppState extends State<ArizaBildirimMobileApp> {
  final FcmService _fcmService = FcmService();

  bool _isInitializing = true;
  String? _notificationWarning;

  final GlobalKey<ScaffoldMessengerState> _messengerKey =
      GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();

    unawaited(_initializeNotificationState());
  }

  Future<void> _initializeNotificationState() async {
    try {
      await _fcmService.synchronizeNotificationState();
    } catch (e) {
      debugPrint('Bildirim başlangıç kontrolü başarısız: $e');

      _notificationWarning =
          'Bildirim durumu doğrulanamadı. '
          'İnternet bağlantınızı kontrol edin.';
    } finally {
      if (mounted) {
        setState(() {
          _isInitializing = false;
        });

        if (_notificationWarning != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _messengerKey.currentState?.showSnackBar(
              SnackBar(
                content: Text(_notificationWarning!),
                duration: const Duration(seconds: 8),
              ),
            );
          });
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Arıza Bildirim Mobil',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: _messengerKey,
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.blue),
      home: _isInitializing
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : const SplashScreen(),
    );
  }
}
