import 'package:flutter/material.dart';

import '../models/app_version_info.dart';
import '../services/app_update_service.dart';
import '../services/auth_service.dart';
import '../services/fcm_service.dart';
import '../services/token_storage_service.dart';
import '../widgets/login/login_button.dart';
import '../widgets/login/login_error_box.dart';
import '../widgets/login/login_header.dart';
import '../widgets/login/login_text_field.dart';
import 'home_screen.dart';

class LoginScreen extends StatefulWidget {
  final String? initialMessage;

  const LoginScreen({super.key, this.initialMessage});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final AuthService _authService = AuthService();
  final FcmService _fcmService = FcmService();
  final TokenStorageService _tokenStorageService = TokenStorageService();
  final AppUpdateService _appUpdateService = AppUpdateService();

  final TextEditingController _emailController = TextEditingController();

  final TextEditingController _passwordController = TextEditingController();

  bool _isLoading = false;
  String? _errorMessage;
  bool _obscurePassword = true;
  bool _rememberMe = false;
  String _appVersion = '';

  @override
  void initState() {
    super.initState();

    if (widget.initialMessage != null && widget.initialMessage!.isNotEmpty) {
      _errorMessage = widget.initialMessage;
    }

    _loadRememberedLogin();
    _loadAppVersion();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkForUpdate();
    });
  }

  Future<void> _loadAppVersion() async {
    try {
      final version = await _appUpdateService.getCurrentVersion();

      if (!mounted) return;

      setState(() {
        _appVersion = version;
      });
    } catch (_) {
      // Sürüm bilgisi okunamazsa login ekranını etkileme.
    }
  }

  Future<void> _loadRememberedLogin() async {
    final rememberedUsername = await _tokenStorageService
        .getRememberedUsername();

    final rememberedPassword = await _tokenStorageService
        .getRememberedPassword();

    if (!mounted) return;

    setState(() {
      if (rememberedUsername != null && rememberedUsername.isNotEmpty) {
        _emailController.text = rememberedUsername;
        _rememberMe = true;
      }

      if (rememberedPassword != null && rememberedPassword.isNotEmpty) {
        _passwordController.text = rememberedPassword;
        _rememberMe = true;
      }
    });
  }

  Future<void> _checkForUpdate() async {
    try {
      final versionInfo = await _appUpdateService.getAppVersionInfo();

      final currentVersion = await _appUpdateService.getCurrentVersion();

      final hasUpdate = _appUpdateService.isNewerVersion(
        currentVersion: currentVersion,
        latestVersion: versionInfo.latestVersion,
      );

      if (!hasUpdate || !mounted) {
        return;
      }

      await _showUpdateDialog(
        versionInfo: versionInfo,
        currentVersion: currentVersion,
      );
    } catch (_) {
      // Güncelleme kontrolü başarısız olursa
      // kullanıcının giriş yapmasını engellemiyoruz.
    }
  }

  Future<void> _showUpdateDialog({
    required AppVersionInfo versionInfo,
    required String currentVersion,
  }) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: !versionInfo.isMandatory,
      builder: (dialogContext) {
        return PopScope(
          canPop: !versionInfo.isMandatory,
          child: AlertDialog(
            title: const Text('Yeni Sürüm Mevcut'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Mevcut sürüm: $currentVersion\n'
                  'Yeni sürüm: ${versionInfo.latestVersion}',
                ),
                if (versionInfo.releaseNotes.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(versionInfo.releaseNotes),
                ],
              ],
            ),
            actions: [
              if (!versionInfo.isMandatory)
                TextButton(
                  onPressed: () {
                    Navigator.of(dialogContext).pop();
                  },
                  child: const Text('Daha Sonra'),
                ),
              FilledButton(
                onPressed: () async {
                  if (!versionInfo.isMandatory) {
                    Navigator.of(dialogContext).pop();
                  }

                  try {
                    await _appUpdateService.downloadAndInstallApk(
                      downloadUrl: versionInfo.downloadUrl,
                      version: versionInfo.latestVersion,
                    );
                  } catch (e) {
                    if (!mounted) return;

                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(_getReadableErrorMessage(e))),
                    );
                  }
                },
                child: const Text('Güncelle'),
              ),
            ],
          ),
        );
      },
    );
  }

  String _getReadableErrorMessage(Object error) {
    return error.toString().replaceFirst('Exception: ', '');
  }

  // Kullanıcı giriş işlemi

  Future<void> _login() async {
    if (_isLoading) return;

    final email = _emailController.text.trim();
    final password = _passwordController.text.trim();

    if (email.isEmpty || password.isEmpty) {
      setState(() {
        _errorMessage = 'Email ve şifre boş olamaz.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    String? accessToken;
    String? notificationWarning;

    try {
      // Önce kullanıcı kimliğini doğrula.
      accessToken = await _authService.login(email: email, password: password);

      // Oturumu kaydetmeden önce bildirim tercihini kapalı tut.
      await _tokenStorageService.saveNotificationsEnabled(false);

      // Oturum bilgisini cihazda sakla.
      await _tokenStorageService.saveAccessToken(accessToken);

      // Beni hatırla işlemleri.
      if (_rememberMe) {
        await _tokenStorageService.saveRememberedUsername(email);
        await _tokenStorageService.saveRememberedPassword(password);
      } else {
        await _tokenStorageService.clearRememberedLogin();
      }

      // Bildirimleri etkinleştir.
      try {
        await _fcmService.enableNotifications(accessToken: accessToken);
      } catch (_) {
        // Bildirim kaydı başarısız olsa bile
        // başarılı kullanıcı girişini engelleme.
        await _tokenStorageService.saveNotificationsEnabled(false);

        notificationWarning =
            'Bildirimler etkinleştirilemedi. '
            'Bildirim ayarlarından tekrar deneyebilirsiniz.';
      }

      if (!mounted) return;

      Navigator.of(
        context,
      ).pushReplacement(MaterialPageRoute(builder: (_) => const HomeScreen()));

      if (notificationWarning != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(notificationWarning)));
      }
    } catch (e) {
      // Giriş tamamlanamadıysa yarım kalan oturumu temizle.
      if (accessToken != null) {
        try {
          await _tokenStorageService.deleteAccessToken();
        } catch (_) {
          // Temizlik hatası asıl giriş hatasını gizlemesin.
        }
      }

      if (!mounted) return;

      setState(() {
        _errorMessage = _getReadableErrorMessage(e);
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Widget _buildRememberMeCheckbox() {
    return Align(
      alignment: Alignment.centerLeft,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: _isLoading
            ? null
            : () {
                setState(() {
                  _rememberMe = !_rememberMe;
                });
              },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Checkbox(
                value: _rememberMe,
                onChanged: _isLoading
                    ? null
                    : (value) {
                        setState(() {
                          _rememberMe = value ?? false;
                        });
                      },
              ),
              const Text(
                'Beni Hatırla',
                style: TextStyle(fontSize: 14, color: Colors.black87),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F5),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Card(
                elevation: 8,
                shadowColor: Colors.black26,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const LoginHeader(),
                      const SizedBox(height: 26),
                      LoginTextField(
                        controller: _emailController,
                        label: 'Email',
                        icon: Icons.email_outlined,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                      ),
                      const SizedBox(height: 14),
                      LoginTextField(
                        controller: _passwordController,
                        label: 'Şifre',
                        icon: Icons.lock_outline,
                        obscureText: _obscurePassword,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) {
                          if (!_isLoading) {
                            _login();
                          }
                        },
                        suffixIcon: IconButton(
                          onPressed: _isLoading
                              ? null
                              : () {
                                  setState(() {
                                    _obscurePassword = !_obscurePassword;
                                  });
                                },
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      _buildRememberMeCheckbox(),
                      const SizedBox(height: 8),
                      if (_errorMessage != null)
                        LoginErrorBox(message: _errorMessage!),
                      LoginButton(isLoading: _isLoading, onPressed: _login),
                      const SizedBox(height: 18),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          _appVersion.isEmpty ? '' : 'v$_appVersion',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.black87,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
