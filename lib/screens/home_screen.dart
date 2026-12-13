import 'dart:async';
import 'dart:io';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../models/ariza_bildirim_model.dart';
import '../services/ariza_bildirim_service.dart';
import '../services/ariza_signalr_service.dart';
import '../services/fcm_service.dart';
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

  final FcmService _fcmService = FcmService();

  StreamSubscription<RemoteMessage>? _messageSubscription;

  bool _isLoading = true;
  bool _isFetching = false;
  bool _isNetworkError = false;

  bool _notificationsEnabled = false;
  bool _notificationStateLoaded = false;
  bool _isNotificationBusy = false;
  bool _notificationStateUncertain = false;

  bool _isLoggingOut = false;
  bool _isSignalRStarting = false;

  String? _errorMessage;

  List<ArizaBildirimModel> _aktifArizalar = [];

  static const String _networkErrorMessage =
      'Sunucuya ulaşılamadı. '
      'Lütfen kurum ağına bağlı olduğunuzu kontrol edin.';

  // Bildirim durumunu oku

  Future<void> _loadNotificationState() async {
    if (_isLoggingOut || _isNotificationBusy) return;

    try {
      final enabled = await _fcmService.areNotificationsEnabled();

      if (!mounted || _isLoggingOut || _isNotificationBusy) {
        return;
      }

      setState(() {
        _notificationsEnabled = enabled;
        _notificationStateLoaded = true;
      });
    } catch (_) {
      if (!mounted || _isLoggingOut) return;

      setState(() {
        _notificationStateLoaded = true;
        _notificationStateUncertain = true;
      });
    }
  }

  // Ana ekran verilerini yükle

  Future<void> _loadScreenData() async {
    if (!mounted || _isLoggingOut || _isFetching) return;

    _isFetching = true;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _isNetworkError = false;
    });

    try {
      final token = await _tokenStorageService.getAccessToken();

      if (!mounted || _isLoggingOut) return;

      if (token == null || token.isEmpty) {
        await _logout();
        return;
      }

      final arizalar = await _arizaBildirimService
          .getActiveArizaBildirimleri()
          .timeout(const Duration(seconds: 10));

      if (!mounted || _isLoggingOut) return;

      try {
        final ids = arizalar.map((ariza) => ariza.id).toList();

        await _arizaBildirimService
            .markSeen(ids)
            .timeout(const Duration(seconds: 5));
      } catch (_) {
        // Görüldü bilgisi gönderilemese bile
        // liste gösterilmeye devam eder.
      }

      if (!mounted || _isLoggingOut) return;

      setState(() {
        _aktifArizalar = arizalar;
        _isLoading = false;
      });
    } on UnauthorizedException {
      await _logout(
        initialMessage: 'Oturum süresi doldu. Lütfen tekrar giriş yapın.',
      );
    } on SocketException {
      _showNetworkError();
    } on TimeoutException {
      _showNetworkError();
    } on http.ClientException {
      _showNetworkError();
    } catch (e) {
      if (!mounted || _isLoggingOut) return;

      if (_isNetworkException(e)) {
        _showNetworkError();
      } else {
        setState(() {
          _errorMessage = _getReadableErrorMessage(e);
          _isLoading = false;
        });
      }
    } finally {
      _isFetching = false;
    }
  }

  // Ağ hatalarını yönet

  void _showNetworkError() {
    if (!mounted || _isLoggingOut) return;

    setState(() {
      _errorMessage = _networkErrorMessage;
      _isNetworkError = true;
      _isLoading = false;

      // Kurum ağı dışında eski arıza verilerini gösterme.
      _aktifArizalar = [];
    });
  }

  bool _isNetworkException(Object error) {
    final message = error.toString().toLowerCase();

    return message.contains('socketexception') ||
        message.contains('clientexception') ||
        message.contains('connection refused') ||
        message.contains('connection failed') ||
        message.contains('failed host lookup') ||
        message.contains('network is unreachable') ||
        message.contains('timed out') ||
        message.contains('timeout') ||
        message.contains('kurum ağı') ||
        message.contains('sunucuya ulaşılamadı');
  }

  String _getReadableErrorMessage(Object error) {
    if (_isNetworkException(error)) {
      return _networkErrorMessage;
    }

    return error.toString().replaceFirst('Exception: ', '');
  }

  // Bildirimleri aç veya kapat

  Future<void> _toggleNotifications() async {
    if (_isNotificationBusy || _isLoggingOut || !_notificationStateLoaded) {
      return;
    }

    // Önceki kapatma işlemi doğrulanamadıysa
    // yeniden kapatmayı dene.
    final shouldDisable = _notificationsEnabled || _notificationStateUncertain;

    setState(() {
      _isNotificationBusy = true;
    });

    try {
      if (shouldDisable) {
        await _fcmService.disableNotifications();

        if (mounted) {
          setState(() {
            _notificationsEnabled = false;
            _notificationStateUncertain = false;
          });
        }

        try {
          await LocalNotificationService.cancelAllNotifications();
        } catch (_) {
          // Mevcut bildirimlerin temizlenememesi,
          // başarılı FCM kapatma işlemini değiştirmez.
        }

        _showMessage('Bildirimler kapatıldı.');
      } else {
        final accessToken = await _tokenStorageService.getAccessToken();

        if (accessToken == null || accessToken.isEmpty) {
          throw Exception('Oturum bulunamadı. Lütfen tekrar giriş yapın.');
        }

        await _fcmService.enableNotifications(accessToken: accessToken);

        if (!mounted) return;

        setState(() {
          _notificationsEnabled = true;
          _notificationStateUncertain = false;
        });

        _showMessage('Bildirimler etkinleştirildi.');
      }
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _notificationStateUncertain = true;
      });

      if (shouldDisable) {
        _showMessage(
          'Bildirimlerin tamamen kapatıldığı doğrulanamadı. '
          'İnternet bağlantınızı kontrol edip tekrar deneyin.',
        );
      } else {
        _showMessage(
          'Bildirimler etkinleştirilemedi. '
          'Kurum ağına bağlı olduğunuzu kontrol edin.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isNotificationBusy = false;
        });
      }
    }
  }

  // Kurum ağı dışında da çıkış yap

  Future<void> _logout({String? initialMessage}) async {
    if (_isLoggingOut) return;

    if (_isNotificationBusy) {
      _showMessage('Bildirim işleminin tamamlanmasını bekleyin.');
      return;
    }

    if (!mounted) return;

    setState(() {
      _isLoggingOut = true;
    });

    bool notificationsDisabled = true;

    try {
      await _messageSubscription?.cancel();
    } catch (_) {
      // Yerel çıkış devam etsin.
    }

    _messageSubscription = null;

    try {
      await _fcmService.disableNotifications();
    } catch (_) {
      notificationsDisabled = false;
    }

    try {
      await LocalNotificationService.cancelAllNotifications();
    } catch (_) {
      // Bildirim temizleme hatası çıkışı engellemesin.
    }

    try {
      await _arizaSignalRService.stop().timeout(const Duration(seconds: 5));
    } catch (_) {
      // SignalR hatası yerel çıkışı engellemesin.
    }

    try {
      await _tokenStorageService.deleteAccessToken();
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _isLoggingOut = false;
      });

      _showMessage('Oturum bilgisi silinemedi. Lütfen tekrar deneyin.');

      return;
    }

    if (!mounted) return;

    String? message = initialMessage;

    if (!notificationsDisabled) {
      const warning =
          'Oturum kapatıldı ancak bildirimlerin tamamen '
          'durdurulduğu doğrulanamadı. Gerekirse Android '
          'bildirim ayarlarından bildirimleri kapatın.';

      message = message == null ? warning : '$message\n$warning';
    }

    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => LoginScreen(initialMessage: message)),
      (route) => false,
    );
  }

  // Çıkış onayı

  Future<void> _confirmLogout() async {
    if (_isLoggingOut || _isNotificationBusy) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Çıkış Yap'),
          content: const Text(
            'Oturumunuz kapatılacak ve bu cihazdaki '
            'arıza bildirimleri durdurulacaktır. '
            'Devam etmek istiyor musunuz?',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(false);
              },
              child: const Text('İptal'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(true);
              },
              child: const Text('Çıkış Yap'),
            ),
          ],
        );
      },
    );

    if (confirmed == true && mounted) {
      await _logout();
    }
  }

  // Arıza çözme işlemi

  Future<void> _showResolveConfirmDialog(ArizaBildirimModel ariza) async {
    if (_isLoggingOut || _isNetworkError) return;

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

    if (confirmed != true || !mounted || _isLoggingOut) {
      return;
    }

    try {
      await _arizaBildirimService
          .resolveAriza(ariza.id)
          .timeout(const Duration(seconds: 10));

      if (!mounted || _isLoggingOut) return;

      _showMessage('Arıza çözüldü olarak işaretlendi.');

      await _loadScreenData();
    } on UnauthorizedException {
      await _logout(
        initialMessage: 'Oturum süresi doldu. Lütfen tekrar giriş yapın.',
      );
    } on SocketException {
      _showResolveNetworkError();
    } on TimeoutException {
      _showResolveNetworkError();
    } on http.ClientException {
      _showResolveNetworkError();
    } catch (e) {
      if (_isNetworkException(e)) {
        _showResolveNetworkError();
      } else {
        _showMessage('Arıza çözüldü olarak işaretlenemedi.');
      }
    }
  }

  void _showResolveNetworkError() {
    _showNetworkError();
    _showMessage(_networkErrorMessage);
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  // SignalR bağlantısı

  Future<void> _startSignalR() async {
    if (_isLoggingOut || _isSignalRStarting) return;

    _isSignalRStarting = true;

    try {
      await _arizaSignalRService.start(
        onArizaCozuldu: (arizaId) {
          if (!mounted || _isLoggingOut) return;

          _loadScreenData();

          _showMessage('Bir arıza çözüldü. Liste güncellendi.');
        },
        onArizaIptal: (arizaId) {
          if (!mounted || _isLoggingOut) return;

          _loadScreenData();

          _showMessage('Bir arıza iptal edildi. Liste güncellendi.');
        },
      );

      if (!mounted || _isLoggingOut) {
        await _arizaSignalRService.stop();
      }
    } catch (_) {
      // SignalR bağlantısı kurulamazsa
      // listeleme akışı bozulmasın.
    } finally {
      _isSignalRStarting = false;
    }
  }

  Future<void> _retryConnection() async {
    await _loadScreenData();

    if (!mounted || _isLoggingOut || _isNetworkError) {
      return;
    }

    await _startSignalR();
  }

  // Uygulama yaşam döngüsü

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    _loadNotificationState();
    _loadScreenData();
    _startSignalR();

    _messageSubscription = FirebaseMessaging.onMessage.listen((message) async {
      if (!mounted || _isLoggingOut) return;

      try {
        await LocalNotificationService.showForegroundNotification(message);
      } catch (_) {
        // Yerel bildirim hatası listelemeyi engellemesin.
      }

      if (!mounted || _isLoggingOut) return;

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
    if (state == AppLifecycleState.resumed && !_isLoggingOut) {
      _loadNotificationState();
      _loadScreenData();
      _startSignalR();
    }
  }

  // Bildirim durum metinleri

  String get _notificationStatusText {
    if (!_notificationStateLoaded) {
      return 'Kontrol ediliyor';
    }

    if (_isNotificationBusy) {
      return 'İşlem yapılıyor';
    }

    if (_notificationStateUncertain) {
      return 'Doğrulanamadı';
    }

    return _notificationsEnabled ? 'Açık' : 'Kapalı';
  }

  String get _notificationActionText {
    if (_notificationStateUncertain) {
      return 'Bildirimleri Kapatmayı Tekrar Dene';
    }

    return _notificationsEnabled ? 'Bildirimleri Kapat' : 'Bildirimleri Aç';
  }

  IconData get _notificationIcon {
    if (_notificationStateUncertain) {
      return Icons.warning_amber_rounded;
    }

    return _notificationsEnabled
        ? Icons.notifications_active_outlined
        : Icons.notifications_off_outlined;
  }

  bool get _canToggleNotifications {
    return _notificationStateLoaded && !_isNotificationBusy && !_isLoggingOut;
  }

  // Ana ekran

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: _buildAppBar(),
      body: _isLoggingOut
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('Çıkış yapılıyor...'),
                ],
              ),
            )
          : RefreshIndicator(
              onRefresh: _retryConnection,
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _buildBody(),
            ),
    );
  }

  // Üst menü

  AppBar _buildAppBar() {
    return AppBar(
      title: const Text('Arıza Bildirim Mobil'),
      actions: [
        IconButton(
          onPressed: _isLoggingOut || _isFetching ? null : _retryConnection,
          icon: const Icon(Icons.refresh),
          tooltip: 'Yenile',
        ),
        IconButton(
          onPressed: _canToggleNotifications ? _toggleNotifications : null,
          icon: Icon(
            _notificationIcon,
            color: _notificationStateUncertain
                ? Colors.orange
                : _notificationsEnabled
                ? Colors.green
                : Colors.grey,
          ),
          tooltip: _notificationActionText,
        ),
        IconButton(
          onPressed: _isLoggingOut || _isNotificationBusy
              ? null
              : _confirmLogout,
          icon: const Icon(Icons.logout),
          tooltip: 'Çıkış Yap',
        ),
      ],
    );
  }

  // Ekran içeriği

  Widget _buildBody() {
    if (_isNetworkError) {
      return _buildNetworkErrorView();
    }

    if (_errorMessage != null) {
      return ArizaErrorView(message: _errorMessage!);
    }

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        _buildNotificationStatusCard(),

        const SizedBox(height: 16),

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

  // Bildirim durum kartı

  Widget _buildNotificationStatusCard() {
    final color = _notificationStateUncertain
        ? Colors.orange
        : _notificationsEnabled
        ? Colors.green
        : Colors.grey;

    return Card(
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(_notificationIcon, color: color, size: 28),

            const SizedBox(width: 12),

            const Expanded(
              child: Text(
                'Bildirimler',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),

            Text(
              _notificationStatusText,
              style: TextStyle(color: color, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    );
  }

  // Kurum ağı hata ekranı

  Widget _buildNetworkErrorView() {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(24),
      children: [
        const SizedBox(height: 32),

        Icon(Icons.wifi_off_rounded, size: 80, color: Colors.grey.shade600),

        const SizedBox(height: 20),

        const Text(
          'Kurum Ağına Erişilemiyor',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),

        const SizedBox(height: 12),

        Text(
          'Arıza kayıtlarını görüntüleyebilmek için '
          'kurum ağına bağlanmanız gerekmektedir.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 15, color: Colors.grey.shade700),
        ),

        const SizedBox(height: 24),

        _buildNotificationStatusCard(),

        const SizedBox(height: 12),

        const Text(
          'Kurum ağı dışında da bildirim alabilirsiniz. '
          'Dilerseniz bildirimleri kapatabilir veya '
          'oturumunuzu sonlandırabilirsiniz.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: Colors.grey),
        ),

        const SizedBox(height: 24),

        OutlinedButton.icon(
          onPressed: _isFetching || _isLoggingOut ? null : _retryConnection,
          icon: const Icon(Icons.refresh),
          label: const Text('Tekrar Dene'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(double.infinity, 48),
          ),
        ),

        const SizedBox(height: 12),

        FilledButton.icon(
          onPressed: _canToggleNotifications ? _toggleNotifications : null,
          icon: _isNotificationBusy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Icon(
                  _notificationsEnabled || _notificationStateUncertain
                      ? Icons.notifications_off_outlined
                      : Icons.notifications_active_outlined,
                ),
          label: Text(
            _isNotificationBusy
                ? 'İşlem yapılıyor...'
                : _notificationActionText,
          ),
          style: FilledButton.styleFrom(
            minimumSize: const Size(double.infinity, 48),
          ),
        ),

        const SizedBox(height: 12),

        OutlinedButton.icon(
          onPressed: _isLoggingOut || _isNotificationBusy
              ? null
              : _confirmLogout,
          icon: const Icon(Icons.logout),
          label: const Text('Çıkış Yap'),
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.red,
            minimumSize: const Size(double.infinity, 48),
          ),
        ),
      ],
    );
  }
}
