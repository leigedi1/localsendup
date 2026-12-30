import 'package:flutter/material.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/provider/network/online_session.dart';

/// In-app Airhandup account login / registration dialog for Android.
Future<void> showAndroidAccountDialog(BuildContext context, OnlineSession service) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => _AndroidAccountDialog(service: service),
  );
}

class _AndroidAccountDialog extends StatefulWidget {
  final OnlineSession service;
  const _AndroidAccountDialog({required this.service});

  @override
  State<_AndroidAccountDialog> createState() => _AndroidAccountDialogState();
}

class _AndroidAccountDialogState extends State<_AndroidAccountDialog> {
  final _accountController = TextEditingController();
  final _passwordController = TextEditingController();
  final _emailController = TextEditingController();
  bool _registerMode = false;
  bool _submitting = false;
  bool _acting = false;
  bool _obscure = true;
  String? _localError;

  @override
  void dispose() {
    _accountController.dispose();
    _passwordController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final account = _accountController.text.trim();
    final password = _passwordController.text;
    final email = _emailController.text.trim();
    if (account.isEmpty || password.isEmpty) {
      setState(() => _localError = '请输入账号和密码');
      return;
    }
    if (_registerMode) {
      if (!RegExp(r'^[A-Za-z0-9_.-]{3,32}$').hasMatch(account)) {
        setState(() => _localError = '用户名需为 3~32 位字母、数字、下划线或点');
        return;
      }
      if (password.length < 8 || password.length > 32 || !RegExp(r'[A-Z]').hasMatch(password) || !RegExp(r'[a-z]').hasMatch(password)) {
        setState(() => _localError = '密码需为 8~32 位，且同时包含大小写字母');
        return;
      }
    }
    setState(() {
      _submitting = true;
      _localError = null;
    });
    final err = _registerMode ? await widget.service.androidRegister(account, password, email) : await widget.service.androidLogin(account, password);
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _localError = err;
    });
    if (err == null) {
      await widget.service.androidSetOnline(true);
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = widget.service;
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        if (service.user != null) {
          return AlertDialog(
            icon: Icon(Icons.verified_user_outlined, size: 34, color: colors.primary),
            title: Text(service.user!),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  service.enabled
                      ? (service.peers.isEmpty ? t.up.waiting : '已发现 ${service.peers.length} 台同账户设备')
                      : service.connecting
                      ? t.up.onlineStarting
                      : '已登录 Airhandup 账户，开启在线传输后可与同账户设备 P2P 直连。',
                ),
                if (service.error != null) ...[
                  const SizedBox(height: 10),
                  Text(service.error!, style: TextStyle(color: colors.error, fontSize: 13)),
                ],
              ],
            ),
            actions: [
              TextButton(onPressed: _acting ? null : () => Navigator.pop(context), child: Text(t.general.close)),
              TextButton(
                onPressed: _acting
                    ? null
                    : () async {
                        setState(() => _acting = true);
                        try {
                          await service.androidLogout();
                          if (context.mounted) Navigator.pop(context);
                        } finally {
                          if (mounted) setState(() => _acting = false);
                        }
                      },
                child: Text(t.up.signout),
              ),
              FilledButton(
                onPressed: _acting
                    ? null
                    : () async {
                        setState(() => _acting = true);
                        try {
                          final next = !service.enabled && !service.connecting;
                          await service.androidSetOnline(next);
                          if (context.mounted && service.error == null) Navigator.pop(context);
                        } finally {
                          if (mounted) setState(() => _acting = false);
                        }
                      },
                child: Text(service.enabled || service.connecting ? t.up.stop : t.up.connect),
              ),
            ],
          );
        }

        return AlertDialog(
          title: Text(_registerMode ? t.up.register : t.up.login),
          scrollable: true,
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '使用 Airhandup 账户登录，同一账户设备可跨网络 P2P 直连传文件。',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _accountController,
                  enabled: !_submitting,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: _registerMode ? '用户名' : '用户名或邮箱',
                    prefixIcon: const Icon(Icons.person_outline_rounded),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _passwordController,
                  enabled: !_submitting,
                  obscureText: _obscure,
                  textInputAction: _registerMode ? TextInputAction.next : TextInputAction.done,
                  onSubmitted: _registerMode ? null : (_) => _submit(),
                  decoration: InputDecoration(
                    labelText: '密码',
                    prefixIcon: const Icon(Icons.lock_outline_rounded),
                    suffixIcon: IconButton(
                      icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                ),
                if (_registerMode) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: _emailController,
                    enabled: !_submitting,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _submit(),
                    decoration: const InputDecoration(
                      labelText: '邮箱（可选，用于找回密码）',
                      prefixIcon: Icon(Icons.email_outlined),
                    ),
                  ),
                ],
                if (_localError != null) ...[
                  const SizedBox(height: 10),
                  Text(_localError!, style: TextStyle(color: colors.error, fontSize: 13)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: _submitting ? null : () => Navigator.pop(context),
              child: Text(t.general.cancel),
            ),
            TextButton(
              onPressed: _submitting
                  ? null
                  : () => setState(() {
                      _registerMode = !_registerMode;
                      _localError = null;
                    }),
              child: Text(_registerMode ? '已有账号？登录' : t.up.register),
            ),
            FilledButton(
              onPressed: _submitting ? null : _submit,
              child: _submitting
                  ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(_registerMode ? t.up.register : t.up.login),
            ),
          ],
        );
      },
    );
  }
}
