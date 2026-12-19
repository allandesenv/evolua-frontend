import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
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
  final _confirmation = TextEditingController();
  bool _configuring = false;
  bool _busy = false;
  String? _message;

  Future<void> _run({required bool enroll}) async {
    if (_busy || _credential.text.isEmpty) return;
    final credential = _credential.text;
    if (enroll && (credential.runes.length < 12 ||
        credential != _confirmation.text)) {
      setState(() => _message =
          'Use pelo menos 12 caracteres e confirme a mesma credencial.');
      return;
    }
    _credential.clear();
    _confirmation.clear();
    setState(() { _busy = true; _message = null; });
    try {
      if (enroll) {
        await ref.read(privateEnrollmentProvider)(credential);
      } else {
        await ref.read(privateUnlockProvider)(credential);
      }
      if (mounted && enroll) {
        setState(() {
          _configuring = false;
          _message = 'Espaço configurado. Digite sua credencial para desbloquear.';
        });
      }
    } catch (_) {
      if (kDebugMode) debugPrint('EVP_QA ACCESS_ACTION_FAILED');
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
    _confirmation.clear();
    _confirmation.dispose();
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
              if (_configuring) ...[
                TextField(controller: _confirmation, obscureText: true,
                  enabled: !_busy, autocorrect: false, enableSuggestions: false,
                  decoration: const InputDecoration(labelText: 'Confirme a credencial')),
                const SizedBox(height: 12),
                const Text('Use pelo menos 12 caracteres. Não reutilize a senha da conta.'),
              ],
              FilledButton(onPressed: _busy ? null : () => _run(enroll: _configuring),
                child: Text(_configuring ? 'Confirmar configuração' : 'Desbloquear')),
              OutlinedButton(onPressed: _busy ? null : () {
                _credential.clear();
                _confirmation.clear();
                setState(() {
                  _configuring = !_configuring;
                  _message = null;
                });
              }, child: Text(_configuring ? 'Voltar' : 'Configurar espaço privado')),
              if (_busy) const LinearProgressIndicator(),
              if (_message != null) Text(_message!),
            ],
          );
        },
      ),
    );
  }
}
