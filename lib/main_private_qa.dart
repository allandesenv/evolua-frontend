import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'features/auth/application/auth_controller.dart';
import 'features/auth/application/private_identity_provider.dart';
import 'features/auth/presentation/private_access_panel.dart';
import 'features/emotional/presentation/private_emotional_panel.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: MaterialApp(home: _QaHome())));
}

class _QaHome extends ConsumerStatefulWidget {
  const _QaHome();
  @override
  ConsumerState<_QaHome> createState() => _QaHomeState();
}

class _QaHomeState extends ConsumerState<_QaHome> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _loginFailed = false;

  Future<void> _login() async {
    if (_busy) return;
    setState(() { _busy = true; _loginFailed = false; });
    final password = _password.text;
    _password.clear();
    try {
      await ref.read(authControllerProvider.notifier).login(
          email: _email.text.trim(), password: password);
    } catch (_) {
      if (mounted) setState(() => _loginFailed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.clear();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!privateIdentityEnabled) {
      return const Scaffold(body: Center(child: Text('QA privada desabilitada')));
    }
    ref.watch(privateAuthObserverProvider);
    final auth = ref.watch(authControllerProvider);
    final session = auth.asData?.value;
    return Scaffold(
      appBar: AppBar(title: const Text('Evolua — QA privada'),
        actions: [
          if (session != null)
            TextButton(onPressed: () async {
              await ref.read(privateOfflineAccessProvider).lock();
            }, child: const Text('Bloquear')),
          if (session != null)
            TextButton(onPressed: () async {
              await ref.read(authControllerProvider.notifier).logout();
            }, child: const Text('Sair')),
        ]),
      body: auth.isLoading ? const Center(child: CircularProgressIndicator())
        : session != null
          ? PrivateAccessPanel(key: ValueKey(session.userId),
              child: const PrivateEmotionalPanel())
          : ListView(padding: const EdgeInsets.all(24), children: [
              const Text('Ambiente de testes. Utilize somente dados sintéticos.'),
              TextField(controller: _email, keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'E-mail de teste')),
              TextField(controller: _password, obscureText: true,
                decoration: const InputDecoration(labelText: 'Senha de teste')),
              FilledButton(onPressed: _busy ? null : _login,
                child: const Text('Entrar')),
              if (auth.hasError || _loginFailed) const Text('Não foi possível entrar.'),
            ]),
    );
  }
}
