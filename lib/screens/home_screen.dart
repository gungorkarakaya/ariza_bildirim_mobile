import 'dart:async';
import 'dart:io';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../models/ariza_bildirim_model.dart';
import '../services/ariza_bildirim_service.dart';
import '../services/ariza_signalr_service.dart';
import '../services/device_token_service.dart';
import '../services/local_notification_service.dart';
import '../services/token_storage_service.dart';
import '../widgets/ariza/ariza_card.dart';
import '../widgets/ariza/ariza_empty_state.dart';
import '../widgets/ariza/ariza_error_view.dart';
import 'login_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final TokenStorageService _tokenStorageService = TokenStorageService();
  final ArizaBildirimService _arizaBildirimService = ArizaBildirimService();
  final ArizaSignalRService _arizaSignalRService = ArizaSignalRService();
  final DeviceTokenService _deviceTokenService = DeviceTokenService();

  StreamSubscription<RemoteMessage>? _messageSubscription;

  bool _isLoading = true;
  String? _errorMessage;
  List<ArizaBildirimModel> _aktifArizalar = [];

  static const String _networkErrorMessage =
      'Sunucuya ulaşılamadı. Lütfen kurum ağına bağlı olduğunuzu kontrol edin.';

  Future<void> _loadScreenData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final token = await _tokenStorageService.getAccessToken();

      if (!mounted) return;

      if (token == null || token.isEmpty) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const LoginScreen()),
        );
        return;
      }

      final arizalar = await _arizaBildirimService.getActiveArizaBildirimleri();

      try {
        final ids = arizalar.map((ariza) => ariza.id).toList();
        await _arizaBildirimService.markSeen(ids);
      } catch (_) {
        // Görüldü bilgisi gönderilemese bile liste gösterilmeye devam eder.
      }

      if (!mounted) return;

      setState(() {
        _aktifArizalar = arizalar;
        _isLoading = false;
      });
    } on UnauthorizedException catch (_) {
      await _tokenStorageService.deleteAccessToken();

      if (!mounted) return;

      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => const LoginScreen(
            initialMessage: 'Oturum süresi doldu. Lütfen tekrar giriş yapın.',
          ),
        ),
      );
    } on SocketException catch (_) {
      _showNetworkError();
    } on TimeoutException catch (_) {
      _showNetworkError();
    } on http.ClientException catch (_) {
      _showNetworkError();
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _errorMessage = _getReadableErrorMessage(e);
        _isLoading = false;
      });
    }
  }

  void _showNetworkError() {
    if (!mounted) return;

    setState(() {
      _errorMessage = _networkErrorMessage;
      _isLoading = false;
    });
  }

  String _getReadableErrorMessage(Object error) {
    final message = error.toString();

    final lowerMessage = message.toLowerCase();

    if (lowerMessage.contains('socketexception') ||
        lowerMessage.contains('clientexception') ||
        lowerMessage.contains('connection refused') ||
        lowerMessage.contains('connection failed') ||
        lowerMessage.contains('failed host lookup') ||
        lowerMessage.contains('network is unreachable') ||
        lowerMessage.contains('timed out') ||
        lowerMessage.contains('timeout')) {
      return _networkErrorMessage;
    }

    if (message.startsWith('Exception: ')) {
      return message.substring('Exception: '.length);
    }

    return message;
  }

  Future<void> _logout() async {
    final accessToken = await _tokenStorageService.getAccessToken();
    final fcmToken = await FirebaseMessaging.instance.getToken();

    // Sunucuya erişilebiliyorsa DB kaydını pasifleştir.
    if (accessToken != null &&
        accessToken.isNotEmpty &&
        fcmToken != null &&
        fcmToken.isNotEmpty) {
      try {
        await _deviceTokenService.unregisterDeviceToken(
          accessToken: accessToken,
          fcmToken: fcmToken,
        );
      } catch (_) {
        // Kurum dışındayken backend'e ulaşılamayabilir.
        // Sunucuya ulaşılamaması yerel çıkışı engellemez.
      }
    }

    // Logout sonrasında yeni FCM token üretilmesini engelle.
    try {
      await FirebaseMessaging.instance.setAutoInitEnabled(false);
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {
      // Firebase işlemi başarısız olsa bile çıkış devam etsin.
    }

    await _messageSubscription?.cancel();
    _messageSubscription = null;

    await _arizaSignalRService.stop();
    await _tokenStorageService.deleteAccessToken();

    if (!mounted) return;

    Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute(builder: (_) => const LoginScreen()));
  }

  Future<void> _showResolveConfirmDialog(ArizaBildirimModel ariza) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Arıza çözüldü mü?'),
          content: Text(
            '${ariza.arizaCesidiAdi.isEmpty ? 'Bu arıza' : ariza.arizaCesidiAdi} '
            'çözüldü olarak işaretlenecek.',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(false);
              },
              child: const Text('İptal'),
            ),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.of(dialogContext).pop(true);
              },
              icon: const Icon(Icons.check_circle_outline),
              label: const Text('Çözüldü Yap'),
            ),
          ],
        );
      },
    );

    if (confirmed != true) {
      return;
    }

    try {
      await _arizaBildirimService.resolveAriza(ariza.id);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Arıza çözüldü olarak işaretlendi.')),
      );

      await _loadScreenData();
    } on UnauthorizedException catch (_) {
      await _tokenStorageService.deleteAccessToken();

      if (!mounted) return;

      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => const LoginScreen(
            initialMessage: 'Oturum süresi doldu. Lütfen tekrar giriş yapın.',
          ),
        ),
      );
    } on SocketException catch (_) {
      _showResolveNetworkError();
    } on TimeoutException catch (_) {
      _showResolveNetworkError();
    } on http.ClientException catch (_) {
      _showResolveNetworkError();
    } catch (_) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Arıza çözüldü olarak işaretlenemedi.')),
      );
    }
  }

  void _showResolveNetworkError() {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Sunucuya ulaşılamadı. Lütfen kurum ağına bağlı olduğunuzu kontrol edin.',
        ),
      ),
    );
  }

  Future<void> _startSignalR() async {
    try {
      await _arizaSignalRService.start(
        onArizaCozuldu: (arizaId) {
          if (!mounted) return;

          _loadScreenData();

          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Bir arıza çözüldü. Liste güncellendi.'),
            ),
          );
        },
        onArizaIptal: (arizaId) {
          if (!mounted) return;

          _loadScreenData();

          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Bir arıza iptal edildi. Liste güncellendi.'),
            ),
          );
        },
      );
    } catch (_) {
      // SignalR bağlantısı kurulamazsa listeleme akışı bozulmasın.
    }
  }

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    _loadScreenData();
    _startSignalR();

    _messageSubscription = FirebaseMessaging.onMessage.listen((message) async {
      await LocalNotificationService.showForegroundNotification(message);

      if (!mounted) return;

      await _loadScreenData();
    });
  }

  @override
  void dispose() {
    _messageSubscription?.cancel();
    _arizaSignalRService.stop();

    WidgetsBinding.instance.removeObserver(this);

    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadScreenData();
      _startSignalR();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: _buildAppBar(),
      body: RefreshIndicator(
        onRefresh: _loadScreenData,
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _buildBody(),
      ),
    );
  }

  AppBar _buildAppBar() {
    return AppBar(
      title: const Text('Arıza Bildirim Mobil'),
      actions: [
        IconButton(
          onPressed: _loadScreenData,
          icon: const Icon(Icons.refresh),
          tooltip: 'Yenile',
        ),
        IconButton(
          onPressed: _logout,
          icon: const Icon(Icons.logout),
          tooltip: 'Çıkış Yap',
        ),
      ],
    );
  }

  Widget _buildBody() {
    if (_errorMessage != null) {
      return ArizaErrorView(message: _errorMessage!);
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Aktif Arızalar',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Text(
          'Çözülmemiş arızalar aşağıda listelenir.',
          style: TextStyle(color: Colors.grey.shade700),
        ),
        const SizedBox(height: 16),
        if (_aktifArizalar.isEmpty)
          const ArizaEmptyState()
        else
          ..._aktifArizalar.map(
            (ariza) => ArizaCard(
              ariza: ariza,
              onResolvePressed: () => _showResolveConfirmDialog(ariza),
            ),
          ),
      ],
    );
  }
}
