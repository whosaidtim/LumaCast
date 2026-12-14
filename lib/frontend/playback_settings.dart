// Wiedergabeeinstellungen als Bottom-Sheet (Tempo + Stille überspringen).
import 'package:flutter/material.dart';
import '../backend/models.dart';
import '../backend/podcast_service.dart';
import '../backend/player.dart';
import '../backend/store.dart';
import '../backend/import_export.dart';
void showPlaybackSettingsSheet(BuildContext c, Player p) {
  showModalBottomSheet(
    context: c,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => AnimatedBuilder(
      animation: p,
      builder: (c, _) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Wiedergabeeinstellungen',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                const Icon(Icons.speed),
                const SizedBox(width: 10),
                const Text(
                  'Geschwindigkeit',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                Text(
                  '${p.speed}x',
                  style: TextStyle(
                    color: Theme.of(c).colorScheme.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                for (final s in [0.75, 1.0, 1.25, 1.5, 1.75, 2.0])
                  ChoiceChip(
                    label: Text('${s}x'),
                    selected: p.speed == s,
                    onSelected: (_) => p.setSpeed(s),
                  ),
              ],
            ),
            Slider(
              value: p.speed.clamp(0.5, 2.5),
              min: 0.5,
              max: 2.5,
              divisions: 20,
              label: '${p.speed}x',
              onChanged: (v) => p.setSpeed((v * 20).round() / 20),
            ),
            const SizedBox(height: 12),
            const Text(
              'Audio',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                FilterChip(
                  showCheckmark: false,
                  avatar: const Icon(Icons.volume_off, size: 18),
                  label: const Text('Stille überspringen'),
                  selected: p.skipSilence,
                  onSelected: (v) => p.setSkipSilence(v),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Pausen ohne Ton in der Episode werden automatisch übergangen.',
              style: TextStyle(
                fontSize: 12.5,
                color: Theme.of(c).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

