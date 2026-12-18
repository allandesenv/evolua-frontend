import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../application/private_identity_provider.dart';
import '../application/private_enrollment_provider.dart';

/// Candidate panel, deliberately not registered in production navigation.
class PrivateAccessPanel extends ConsumerStatefulWidget {
  const PrivateAccessPanel({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<PrivateAccessPanel> createState() => _PrivateAccessPanelState();
}

class _PrivateAccessPanelState extends ConsumerState<PrivateAccessPanel> {
  final _credential = TextEditingController();
  bool _busy = false;
  String? _message;

  Future<void> _run({required bool enroll}) async {
    if (_busy || _credential.text.isEmpty) return;
    final credential = _credential.text;
    _credential.clear();
    setState(() { _busy = true; _message = null; });
    try {
      if (enroll) {
        await ref.read(privateEnrollmentProvider)(credential);
      } else {
        await ref.read(privateUnlockProvider)(credential);
      }
      if (mounted && enroll) {
        setState(() => _message = 'Espaço configurado. Digite sua credencial para desbloquear.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _message = 'Não foi possível concluir. Verifique sua credencial e tente novamente.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _credential.clear();
    _credential.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!privateIdentityEnabled) return const SizedBox.shrink();
    final access = ref.watch(privateOfflineAccessProvider);
    final identity = ref.watch(privateIdentityProvider);
    return ValueListenableBuilder<bool>(
      valueListenable: access.authorized,
      builder: (context, authorized, _) => ValueListenableBuilder<bool>(
        valueListenable: identity.unlocked,
        builder: (context, unlocked, _) {
          if (authorized && unlocked) return widget.child;
          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text('Seu espaço privado', style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 12),
              const Text('Use uma credencial exclusiva para proteger seus registros neste dispositivo.'),
              const SizedBox(height: 16),
              TextField(controller: _credential, obscureText: true,
                enabled: !_busy, autocorrect: false, enableSuggestions: false,
                decoration: const InputDecoration(labelText: 'Credencial privada')),
              const SizedBox(height: 16),
              FilledButton(onPressed: _busy ? null : () => _run(enroll: false),
                child: const Text('Desbloquear')),
              OutlinedButton(onPressed: _busy ? null : () => _run(enroll: true),
                child: const Text('Configurar espaço privado')),
              if (_busy) const LinearProgressIndicator(),
              if (_message != null) Text(_message!),
            ],
          );
        },
      ),
    );
  }
}
