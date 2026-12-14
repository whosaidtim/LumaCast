import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter/material.dart';

import 'models.dart';

// Echtes Google Cast (Cast-V2-Protokoll) ohne natives SDK:
// Discovery per mDNS (bonsoir), danach TLS-Socket zum Chromecast (Port 8009).
// Das cast-Paket (alt, bonsoir-5-API + KGP-Warnung) wird nicht mehr verwendet.

class CastDevice {
  final String name;
  final String host;
  final int port;
  CastDevice(this.name, this.host, this.port);
}

class _CastSession {
  final SecureSocket socket;
  String? transportId;
  final _incoming = StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get messages => _incoming.stream;
  final List<int> _buf = [];

  _CastSession(this.socket) {
    socket.listen(
      _onData,
      onDone: () {
        if (!_incoming.isClosed) _incoming.close();
      },
      onError: (_) {
        if (!_incoming.isClosed) _incoming.close();
      },
    );
  }

  void _onData(List<int> data) {
    _buf.addAll(data);
    while (_buf.length >= 4) {
      final len = (_buf[0] << 24) | (_buf[1] << 16) | (_buf[2] << 8) | _buf[3];
      if (_buf.length < 4 + len) break;
      final frame = _buf.sublist(4, 4 + len);
      _buf.removeRange(0, 4 + len);
      final payload = _parseCastMessage(frame);
      if (payload != null) _incoming.add(payload);
    }
  }

  static Map<String, dynamic>? _parseCastMessage(List<int> bytes) {
    var i = 0;
    String? payload;
    int readVarint() {
      var result = 0;
      var shift = 0;
      while (i < bytes.length) {
        final b = bytes[i++];
        result |= (b & 0x7f) << shift;
        if ((b & 0x80) == 0) break;
        shift += 7;
      }
      return result;
    }

    while (i < bytes.length) {
      final tag = readVarint();
      final field = tag >> 3;
      final wire = tag & 7;
      if (wire == 0) {
        readVarint();
      } else if (wire == 2) {
        final len = readVarint();
        final chunk = bytes.sublist(i, i + len);
        i += len;
        if (field == 6) payload = utf8.decode(chunk);
      } else {
        break;
      }
    }
    if (payload == null) return null;
    try {
      final decoded = jsonDecode(payload);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  static List<int> _varint(int v) {
    final out = <int>[];
    var x = v;
    do {
      var b = x & 0x7f;
      x >>= 7;
      if (x > 0) b |= 0x80;
      out.add(b);
    } while (x > 0);
    return out;
  }

  static List<int> _fieldVarint(int f, int v) => [
    ((f << 3) | 0),
    ..._varint(v),
  ];
  static List<int> _fieldBytes(int f, List<int> data) => [
    ((f << 3) | 2),
    ..._varint(data.length),
    ...data,
  ];

  void send(
    String namespace,
    String destination,
    Map<String, dynamic> payload,
  ) {
    final msg = <int>[
      ..._fieldVarint(1, 0), // protocol_version = CASTV2_1_0
      ..._fieldBytes(2, utf8.encode('sender-0')),
      ..._fieldBytes(3, utf8.encode(destination)),
      ..._fieldBytes(4, utf8.encode(namespace)),
      ..._fieldVarint(5, 0), // payload_type = STRING
      ..._fieldBytes(6, utf8.encode(jsonEncode(payload))),
    ];
    final frame = Uint8List(4 + msg.length);
    frame[0] = (msg.length >> 24) & 0xff;
    frame[1] = (msg.length >> 16) & 0xff;
    frame[2] = (msg.length >> 8) & 0xff;
    frame[3] = msg.length & 0xff;
    frame.setAll(4, msg);
    socket.add(frame);
  }

  Future<void> close() async {
    try {
      await socket.close();
    } catch (_) {}
    if (!_incoming.isClosed) await _incoming.close();
  }
}

class CastService extends ChangeNotifier {
  static const _nsConnection = 'urn:x-cast:com.google.cast.tp.connection';
  static const _nsHeartbeat = 'urn:x-cast:com.google.cast.tp.heartbeat';
  static const _nsReceiver = 'urn:x-cast:com.google.cast.receiver';
  static const _nsMedia = 'urn:x-cast:com.google.cast.media';

  List<CastDevice> devices = [];
  bool scanning = false;
  String? connectedName;
  String? statusText;
  _CastSession? _session;
  StreamSubscription<Map<String, dynamic>>? _sub;
  int _requestId = 1;

  bool get isConnected => _session != null && connectedName != null;

  Future<void> scan() async {
    if (scanning) return;
    scanning = true;
    statusText = 'Geräte werden gesucht …';
    notifyListeners();
    final found = <String, CastDevice>{};
    BonsoirDiscovery? discovery;
    try {
      discovery = BonsoirDiscovery(type: '_googlecast._tcp');
      await discovery.initialize();
      final sub = discovery.eventStream?.listen((event) {
        if (event is BonsoirDiscoveryServiceFoundEvent) {
          discovery!.serviceResolver.resolveService(event.service);
        } else if (event is BonsoirDiscoveryServiceResolvedEvent) {
          final s = event.service;
          final host = s.hostAddresses.where((h) => h.isNotEmpty).firstOrNull;
          if (host == null || s.port == 0) return;
          final name = s.attributes['fn'] ?? s.attributes['md'] ?? s.name;
          found[s.name] = CastDevice(name, host, s.port);
          devices = found.values.toList();
          statusText = devices.length == 1 ? '1 Gerät gefunden' : '${devices.length} Geräte gefunden';
          notifyListeners();
        }
      });
      await discovery.start();
      await Future.delayed(const Duration(seconds: 6));
      await sub?.cancel();
      await discovery.stop();
      if (devices.isEmpty)
        statusText =
            'Keine Cast-Geräte gefunden (Chromecast muss im selben WLAN sein).';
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
      final socket = await SecureSocket.connect(
        device.host,
        device.port,
        timeout: const Duration(seconds: 10),
        onBadCertificate: (_) => true,
      );
      final session = _CastSession(socket);
      _session = session;
      connectedName = device.name;
      // Heartbeat + Receiver-Status auswerten
      final connected = Completer<void>();
      _sub = session.messages.listen(
        (msg) {
          if (msg['type'] == 'PING') {
            session.send(_nsHeartbeat, session.transportId ?? 'receiver-0', {
              'type': 'PONG',
            });
          } else if (msg['type'] == 'RECEIVER_STATUS' &&
              msg['status']?['applications'] is List &&
              (msg['status']['applications'] as List).isNotEmpty) {
            session.transportId =
                msg['status']['applications'][0]['transportId'];
            if (!connected.isCompleted) connected.complete();
          }
        },
        onDone: () {
          if (_session == session) {
            _session = null;
            connectedName = null;
            statusText = 'Verbindung beendet';
            notifyListeners();
          }
        },
      );
      session.send(_nsConnection, 'receiver-0', {'type': 'CONNECT'});
      session.send(_nsReceiver, 'receiver-0', {
        'type': 'LAUNCH',
        'appId': 'CC1AD845',
        'requestId': _requestId++,
      });
      await connected.future.timeout(const Duration(seconds: 10));
      // Mit der Media-Transport-ID erneut verbinden (Pflicht laut Protokoll)
      session.send(_nsConnection, session.transportId!, {'type': 'CONNECT'});
      statusText = 'Verbunden mit ${device.name}';
      notifyListeners();
      if (ep != null) load(ep);
    } catch (e) {
      statusText = 'Verbindung fehlgeschlagen: $e';
      _session = null;
      connectedName = null;
      notifyListeners();
    }
  }

  String get _dest => _session?.transportId ?? 'receiver-0';

  void load(Episode ep, {double startAt = 0}) {
    _session?.send(_nsMedia, _dest, {
      'type': 'LOAD',
      'requestId': _requestId++,
      'autoplay': true,
      'currentTime': startAt,
      'media': {
        'contentId': ep.url,
        'contentType': 'audio/mpeg',
        'streamType': 'BUFFERED',
        'metadata': {
          'type': 3,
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

  void play() => _session?.send(_nsMedia, _dest, {
    'type': 'PLAY',
    'requestId': _requestId++,
  });
  void pause() => _session?.send(_nsMedia, _dest, {
    'type': 'PAUSE',
    'requestId': _requestId++,
  });
  void seek(Duration pos) => _session?.send(_nsMedia, _dest, {
    'type': 'SEEK',
    'requestId': _requestId++,
    'currentTime': pos.inSeconds.toDouble(),
  });

  Future<void> disconnect() async {
    final s = _session;
    _session = null;
    connectedName = null;
    await _sub?.cancel();
    if (s != null) {
      try {
        s.send(_nsMedia, s.transportId ?? 'receiver-0', {
          'type': 'STOP',
          'requestId': _requestId++,
        });
      } catch (_) {}
      await s.close();
    }
    statusText = 'Getrennt';
    notifyListeners();
  }
}
