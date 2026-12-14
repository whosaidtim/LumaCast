import 'package:flutter/material.dart';

import '../backend/cast_service.dart';
import '../backend/player.dart';

// Google-Cast-Auswahl: Geräte suchen, verbinden, laufende Episode ans Gerät schicken.
void showCastSheet(BuildContext c, CastService cast, Player player) {
  showModalBottomSheet(
    context: c,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => CastSheetBody(cast, player),
  );
}

class CastSheetBody extends StatefulWidget {
  final CastService cast;
  final Player player;
  const CastSheetBody(this.cast, this.player, {super.key});
  @override
  State<CastSheetBody> createState() => _CastSheetBodyState();
}

class _CastSheetBodyState extends State<CastSheetBody> {
  CastService get cast => widget.cast;
  Player get player => widget.player;

  @override
  void initState() {
    super.initState();
    // Scan erst nach dem ersten Frame starten, sonst notifyListeners() während der Build-Phase
    if (!cast.isConnected && cast.devices.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) cast.scan();
      });
    }
  }

  @override
  Widget build(BuildContext c) => AnimatedBuilder(
    animation: Listenable.merge([cast, player]),
    builder: (c, _) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.cast),
              const SizedBox(width: 12),
              const Text(
                'Google Cast',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              if (cast.scanning)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              IconButton(
                icon: const Icon(Icons.refresh),
                tooltip: 'Erneut suchen',
                onPressed: cast.scanning ? null : cast.scan,
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (cast.isConnected) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Theme.of(c).colorScheme.secondaryContainer,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.cast_connected,
                    color: Theme.of(c).colorScheme.onSecondaryContainer,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Verbunden: ${cast.connectedName}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          player.cur?.title ?? 'Keine Episode geladen',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(c).colorScheme.onSecondaryContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      await cast.disconnect();
                      if (mounted) Navigator.of(context).maybePop();
                    },
                    child: const Text('Trennen'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Die laufende Episode wird auf dem Gerät abgespielt. Wiedergabe am Handy pausiert lokal, Steuerung läuft über diese App (Play/Pause, Seekbar).',
            ),
          ] else if (cast.devices.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                cast.statusText ?? 'Keine Cast-Geräte gefunden. Das Gerät muss sich im selben WLAN befinden.',
              ),
            )
          else
            ...cast.devices.map(
              (d) => ListTile(
                leading: const Icon(Icons.tv),
                title: Text(d.name),
                subtitle: Text(d.host),
                trailing: const Icon(Icons.cast),
                onTap: () async {
                  await cast.connect(d, player.cur);
                  if (mounted && cast.isConnected)
                    Navigator.of(context).maybePop();
                },
              ),
            ),
          if (cast.statusText != null &&
              cast.devices.isNotEmpty &&
              !cast.isConnected)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                cast.statusText!,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(c).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
