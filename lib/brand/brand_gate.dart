import 'dart:ui';

import 'package:fl_clash/brand/brand_auth.dart';
import 'package:fl_clash/controller.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class BrandGate extends ConsumerStatefulWidget {
  final Widget child;

  const BrandGate({super.key, required this.child});

  @override
  ConsumerState<BrandGate> createState() => _BrandGateState();
}

class _BrandGateState extends ConsumerState<BrandGate> {
  final _auth = BrandAuthClient();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  BrandSession? _session;
  String? _error;
  bool _loading = true;
  bool _loggingIn = false;
  bool _importing = false;

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _restoreSession() async {
    final session = await _auth.getSavedSession();
    if (!mounted) return;
    setState(() {
      _session = session;
      _loading = false;
    });
    if (session != null) {
      await _ensureBrandProfile(session);
    }
  }

  Future<void> _login() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    if (email.isEmpty || password.isEmpty) {
      setState(() => _error = '请输入邮箱和密码');
      return;
    }

    setState(() {
      _loggingIn = true;
      _error = null;
    });

    try {
      final session = await _auth.login(email: email, password: password);
      if (!mounted) return;
      setState(() => _session = session);
      await _ensureBrandProfile(session);
    } on BrandAuthException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } finally {
      if (mounted) {
        setState(() => _loggingIn = false);
      }
    }
  }

  Future<void> _ensureBrandProfile(BrandSession session) async {
    if (_importing || !session.hasSubscription) return;
    setState(() {
      _importing = true;
      _error = null;
    });

    try {
      await _waitForAppController();
      await _waitForProfiles();
      final profiles = ref.read(profilesProvider);
      final existingIndex = profiles.indexWhere(
        (profile) => profile.label == brandProfileLabel,
      );
      final baseProfile = existingIndex >= 0
          ? profiles[existingIndex].copyWith(url: session.subscribeUrl)
          : Profile.normal(label: brandProfileLabel, url: session.subscribeUrl);
      final updatedProfile = await baseProfile.update();

      appController.putProfile(updatedProfile);
      ref.read(currentProfileIdProvider.notifier).value = updatedProfile.id;
      appController.toPage(PageLabel.proxies);
      appController.applyProfileDebounce(force: true, silence: true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '订阅导入失败：$error');
    } finally {
      if (mounted) {
        setState(() => _importing = false);
      }
    }
  }

  Future<void> _waitForAppController() async {
    for (var i = 0; i < 300; i++) {
      if (appController.isAttach) return;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw const BrandAuthException('客户端初始化未完成，请重新打开应用');
  }

  Future<void> _waitForProfiles() async {
    for (var i = 0; i < 40; i++) {
      if (!ref.read(profilesStreamProvider).isLoading) return;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const _BrandLoadingView();
    }
    if (_session == null) {
      return _BrandLoginView(
        emailController: _emailController,
        passwordController: _passwordController,
        loading: _loggingIn,
        error: _error,
        onLogin: _login,
      );
    }
    return Stack(
      children: [
        widget.child,
        if (_importing) const Positioned.fill(child: _ImportingOverlay()),
        if (_error != null && !_importing)
          Positioned(
            left: 16,
            right: 16,
            top: MediaQuery.of(context).padding.top + 12,
            child: _ErrorBanner(message: _error!),
          ),
      ],
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  final String message;

  const _ErrorBanner({required this.message});

  @override
  Widget build(BuildContext context) {
    return _GlassPanel(
      child: Row(
        children: [
          const Icon(
            CupertinoIcons.exclamationmark_triangle_fill,
            color: Color(0xFFDC2626),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(color: Color(0xFF991B1B), fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

class _BrandLoadingView extends StatelessWidget {
  const _BrandLoadingView();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: Color(0xFFF5F7FA),
      child: Center(child: CupertinoActivityIndicator(radius: 14)),
    );
  }
}

class _ImportingOverlay extends StatelessWidget {
  const _ImportingOverlay();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0x66FFFFFF),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: const Center(
          child: _GlassPanel(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CupertinoActivityIndicator(radius: 13),
                SizedBox(height: 14),
                Text('正在同步订阅和节点...'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BrandLoginView extends StatelessWidget {
  final TextEditingController emailController;
  final TextEditingController passwordController;
  final bool loading;
  final String? error;
  final VoidCallback onLogin;

  const _BrandLoginView({
    required this.emailController,
    required this.passwordController,
    required this.loading,
    required this.error,
    required this.onLogin,
  });

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      child: Stack(
        children: [
          const Positioned(
            top: -90,
            right: -80,
            child: _GradientCircle(
              size: 260,
              colors: [Color(0xFF7DD3FC), Color(0xFF2563EB)],
            ),
          ),
          const Positioned(
            bottom: -120,
            left: -100,
            child: _GradientCircle(
              size: 300,
              colors: [Color(0xFFA7F3D0), Color(0xFF0F766E)],
            ),
          ),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 430),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 20),
                      const _BrandMark(),
                      const SizedBox(height: 28),
                      Text(
                        '登录你的 $brandName 账号',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.5,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        '登录后自动同步订阅，直接选择节点开始使用。',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15,
                          color: Color(0xFF64748B),
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 28),
                      _GlassPanel(
                        child: Column(
                          children: [
                            _AppleInput(
                              controller: emailController,
                              placeholder: '邮箱地址',
                              keyboardType: TextInputType.emailAddress,
                              prefix: CupertinoIcons.mail,
                            ),
                            const SizedBox(height: 12),
                            _AppleInput(
                              controller: passwordController,
                              placeholder: '密码',
                              obscureText: true,
                              prefix: CupertinoIcons.lock,
                              onSubmitted: (_) => loading ? null : onLogin(),
                            ),
                            if (error != null) ...[
                              const SizedBox(height: 14),
                              Text(
                                error!,
                                style: const TextStyle(
                                  color: Color(0xFFDC2626),
                                  fontSize: 13,
                                ),
                              ),
                            ],
                            const SizedBox(height: 18),
                            CupertinoButton(
                              padding: EdgeInsets.zero,
                              onPressed: loading ? null : onLogin,
                              child: Container(
                                height: 52,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0F172A),
                                  borderRadius: BorderRadius.circular(16),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Color(0x330F172A),
                                      blurRadius: 18,
                                      offset: Offset(0, 10),
                                    ),
                                  ],
                                ),
                                child: loading
                                    ? const CupertinoTheme(
                                        data: CupertinoThemeData(
                                          brightness: Brightness.dark,
                                        ),
                                        child: CupertinoActivityIndicator(),
                                      )
                                    : const Text(
                                        '登录并同步节点',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      const Text(
                        '使用你在网站注册的邮箱和密码登录。',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF94A3B8),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BrandMark extends StatelessWidget {
  const _BrandMark();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 78,
        height: 78,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0EA5E9), Color(0xFF1D4ED8), Color(0xFF0F172A)],
          ),
          borderRadius: BorderRadius.circular(24),
          boxShadow: const [
            BoxShadow(
              color: Color(0x332563EB),
              blurRadius: 30,
              offset: Offset(0, 16),
            ),
          ],
        ),
        child: const Icon(
          CupertinoIcons.shield_lefthalf_fill,
          color: Colors.white,
          size: 40,
        ),
      ),
    );
  }
}

class _AppleInput extends StatelessWidget {
  final TextEditingController controller;
  final String placeholder;
  final IconData prefix;
  final TextInputType? keyboardType;
  final bool obscureText;
  final ValueChanged<String>? onSubmitted;

  const _AppleInput({
    required this.controller,
    required this.placeholder,
    required this.prefix,
    this.keyboardType,
    this.obscureText = false,
    this.onSubmitted,
  });

  @override
  Widget build(BuildContext context) {
    return CupertinoTextField(
      controller: controller,
      keyboardType: keyboardType,
      obscureText: obscureText,
      onSubmitted: onSubmitted,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
      placeholder: placeholder,
      prefix: Padding(
        padding: const EdgeInsets.only(left: 14),
        child: Icon(prefix, size: 20, color: const Color(0xFF64748B)),
      ),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFFFF).withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
    );
  }
}

class _GlassPanel extends StatelessWidget {
  final Widget child;

  const _GlassPanel({required this.child});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.78),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: Colors.white.withValues(alpha: 0.72)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x1A0F172A),
                blurRadius: 28,
                offset: Offset(0, 16),
              ),
            ],
          ),
          child: child,
        ),
      ),
    );
  }
}

class _GradientCircle extends StatelessWidget {
  final double size;
  final List<Color> colors;

  const _GradientCircle({required this.size, required this.colors});

  @override
  Widget build(BuildContext context) {
    return ImageFiltered(
      imageFilter: ImageFilter.blur(sigmaX: 36, sigmaY: 36),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(colors: colors),
        ),
      ),
    );
  }
}
