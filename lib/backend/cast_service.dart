import 'dart:async';

import 'package:cast/cast.dart';
import 'package:flutter/material.dart';

import 'models.dart';

// Echtes Google Cast (Cast-V2-Protokoll, mDNS-Discovery) – läuft auf allen Plattformen.
class CastService extends ChangeNotifier {
  List<CastDevice> devices = [];
  bool scanning = false;
  CastSession? session;
  String? connectedName;
  String? statusText;
  int _requestId = 1;

  bool get isConnected => session != null && connectedName != null;

  Future<void> scan() async {
    if (scanning) return;
    scanning = true;
    statusText = 'Geräte werden gesucht …';
    notifyListeners();
    try {
      devices = await CastDiscoveryService().search(
        timeout: const Duration(seconds: 6),
      );
      statusText = devices.isEmpty
          ? 'Keine Cast-Geräte gefunden (Chromecast muss im selben WLAN sein).'
          : '${devices.length} Gerät(e) gefunden';
    } catch (e) {
      statusText = 'Suche fehlgeschlagen: $e';
    }
    scanning = false;
    notifyListeners();
  }

  Future<void> connect(CastDevice device, Episode? ep) async {
    try {
      statusText = 'Verbinde mit ${device.name} …';
      notifyListeners();
      session = await CastSessionManager().startSession(
        device,
        const Duration(seconds: 10),
      );
      connectedName = device.name;
      session!.stateStream.listen((st) {
        if (st == CastSessionState.closed) {
          session = null;
          connectedName = null;
          statusText = 'Verbindung beendet';
          notifyListeners();
        }
      });
      // Default Media Receiver starten
      session!.sendMessage(CastSession.kNamespaceReceiver, {
        'type': 'LAUNCH',
        'appId': 'CC1AD845',
        'requestId': _requestId++,
      });
      // Auf verbundene Media-Session warten (Transport-ID kommt per RECEIVER_STATUS)
      await session!.stateStream
          .firstWhere((s) => s == CastSessionState.connected)
          .timeout(const Duration(seconds: 10));
      statusText = 'Verbunden mit ${device.name}';
      notifyListeners();
      if (ep != null) load(ep);
    } catch (e) {
      statusText = 'Verbindung fehlgeschlagen: $e';
      session = null;
      connectedName = null;
      notifyListeners();
    }
  }

  void load(Episode ep, {double startAt = 0}) {
    if (session == null) return;
    session!.sendMessage(CastSession.kNamespaceMedia, {
      'type': 'LOAD',
      'requestId': _requestId++,
      'autoplay': true,
      'currentTime': startAt,
      'media': {
        'contentId': ep.url,
        'contentType': 'audio/mpeg',
        'streamType': 'BUFFERED',
        'metadata': {
          'type': 3, // audio
          'title': ep.title,
          'subtitle': ep.podcast,
          'images': ep.image.isEmpty
              ? []
              : [
                  {'url': ep.image},
                ],
        },
      },
    });
  }

  void play() => session?.sendMessage(CastSession.kNamespaceMedia, {
    'type': 'PLAY',
    'requestId': _requestId++,
  });
  void pause() => session?.sendMessage(CastSession.kNamespaceMedia, {
    'type': 'PAUSE',
    'requestId': _requestId++,
  });
  void seek(Duration pos) => session?.sendMessage(CastSession.kNamespaceMedia, {
    'type': 'SEEK',
    'requestId': _requestId++,
    'currentTime': pos.inSeconds.toDouble(),
  });

  Future<void> disconnect() async {
    final s = session;
    session = null;
    connectedName = null;
    if (s != null) {
      try {
        s.sendMessage(CastSession.kNamespaceMedia, {
          'type': 'STOP',
          'requestId': _requestId++,
        });
      } catch (_) {}
      await CastSessionManager().endSession(s.sessionId);
    }
    statusText = 'Getrennt';
    notifyListeners();
  }
}
