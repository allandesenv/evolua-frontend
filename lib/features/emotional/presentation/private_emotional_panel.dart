import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/private_core/private_checkin.dart';
import '../application/private_emotional_provider.dart';

/// Isolated QA content. Mount only inside PrivateAccessPanel.
class PrivateEmotionalPanel extends ConsumerStatefulWidget {
  const PrivateEmotionalPanel({super.key});
  @override
  ConsumerState<PrivateEmotionalPanel> createState() => _PrivateEmotionalPanelState();
}

class _PrivateEmotionalPanelState extends ConsumerState<PrivateEmotionalPanel> {
  final _reflection = TextEditingController();
  String _mood = 'calm';
  int _energy = 3;
  bool _busy = false;
  String? _message;
  PrivateCheckIn? _pending;
  List<PrivateCheckIn> _history = [];
  String? _summary;

  Future<void> _load({bool save = false}) async {
    if (_busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      final repository = ref.read(privateCheckInRepositoryProvider);
      final mirror = ref.read(privateLocalMirrorProvider);
      if (save) {
        final draft = _pending ??= PrivateCheckIn.draft(
            mood: _mood, reflection: _reflection.text, energyLevel: _energy);
        await repository.save(draft);
        if (!mounted) return;
        _pending = null;
        _reflection.clear();
      }
      final history = await repository.history();
      if (!mounted) return;
      final now = DateTime.now();
      final start = DateTime(now.year, now.month, now.day - 29);
      final end = DateTime(now.year, now.month, now.day + 1);
      final summary = await mirror.summarize(
          fromInclusive: start.millisecondsSinceEpoch,
          toExclusive: end.millisecondsSinceEpoch);
      if (!mounted) return;
      setState(() {
        _history = history;
        _summary = 'Check-ins nos últimos 30 dias: ${summary.count}';
      });
    } catch (_) {
      if (mounted) setState(() => _message = 'Não foi possível concluir a operação local.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _reflection.clear();
    _reflection.dispose();
    _history = [];
    _pending = null;
    _summary = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      Text('Check-in privado', style: Theme.of(context).textTheme.headlineSmall),
      DropdownButton<String>(value: _mood,
        items: const [
          DropdownMenuItem(value: 'calm', child: Text('Calma')),
          DropdownMenuItem(value: 'happy', child: Text('Alegria')),
          DropdownMenuItem(value: 'sad', child: Text('Tristeza')),
        ], onChanged: _busy || _pending != null ? null :
          (value) => setState(() => _mood = value!)),
      Text('Energia: $_energy'),
      Slider(value: _energy.toDouble(), min: 1, max: 5, divisions: 4,
        onChanged: _busy || _pending != null ? null :
          (value) => setState(() => _energy = value.round())),
      TextField(controller: _reflection, maxLength: 12000, maxLines: 3,
        enabled: !_busy && _pending == null,
        decoration: const InputDecoration(labelText: 'Reflexão')),
      FilledButton(onPressed: _busy ? null : () => _load(save: true),
        child: Text(_pending == null ? 'Registrar' : 'Tentar novamente')),
      OutlinedButton(onPressed: _busy ? null : () => _load(),
        child: const Text('Consultar registros')),
      if (_busy) const LinearProgressIndicator(),
      if (_message != null) Text(_message!),
      Text('Espelho', style: Theme.of(context).textTheme.titleLarge),
      if (_summary != null) Text(_summary!),
      Text('Histórico recente', style: Theme.of(context).textTheme.titleLarge),
      for (final record in _history)
        ListTile(title: Text(record.mood), subtitle: Text(record.reflection),
          trailing: Text('${record.energyLevel}/5')),
    ],
  );
}
