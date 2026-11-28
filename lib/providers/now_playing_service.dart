/*
 * FLauncher
 * Copyright (C) 2021  Étienne Fesser
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program.  If not, see <https://www.gnu.org/licenses/>.
 */

import 'dart:async';

import 'package:flauncher/models/now_playing_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Platform bridge wrapper for `me.efesser.flauncher/media_session`.
class MediaSessionChannel {
  static const String channelName = "me.efesser.flauncher/media_session";

  final MethodChannel _channel;

  MediaSessionChannel([MethodChannel? channel])
      : _channel = channel ?? const MethodChannel(channelName);

  void setSessionChangedHandler(void Function(Map<dynamic, dynamic> payload) handler) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == "onSessionChanged" && call.arguments is Map<dynamic, dynamic>) {
        handler(call.arguments as Map<dynamic, dynamic>);
      }
    });
  }

  void clearHandler() {
    _channel.setMethodCallHandler(null);
  }

  Future<Map<dynamic, dynamic>?> getState() async {
    try {
      return await _channel.invokeMapMethod<dynamic, dynamic>("getState");
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<bool> playPause() => _invokeBool("playPause");

  Future<bool> skipToNext() => _invokeBool("skipToNext");

  Future<bool> skipToPrevious() => _invokeBool("skipToPrevious");

  Future<bool> openApp() => _invokeBool("openApp");

  Future<bool> _invokeBool(String method) async {
    try {
      return (await _channel.invokeMethod<bool>(method)) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}

/// Observes live Android MediaSession state and exposes transport controls.
class NowPlayingService extends ChangeNotifier {
  final MediaSessionChannel _channel;
  final DateTime Function() _clock;

  bool _permitted = false;
  NowPlayingSession? _session;
  bool _disposed = false;

  NowPlayingService({
    MediaSessionChannel? channel,
    DateTime Function()? clock,
    bool autoInit = true,
  })  : _channel = channel ?? MediaSessionChannel(),
        _clock = clock ?? DateTime.now {
    if (autoInit) {
      _channel.setSessionChangedHandler(_applyPayload);
      unawaited(refresh());
    }
  }

  bool get permitted => _permitted;

  NowPlayingSession? get session => _session;

  bool get hasSession => _session != null && _session!.title.isNotEmpty;

  Future<void> refresh() async {
    final Map<dynamic, dynamic>? payload = await _channel.getState();
    if (_disposed || payload == null) {
      return;
    }
    _applyPayload(payload);
  }

  void _applyPayload(Map<dynamic, dynamic> payload) {
    if (_disposed) {
      return;
    }
    final bool nextPermitted = payload["permitted"] == true;
    final Object? rawSession = payload["session"];
    NowPlayingSession? nextSession;
    if (nextPermitted && rawSession is Map<dynamic, dynamic>) {
      final NowPlayingSession parsed = NowPlayingSession.fromMap(rawSession, receivedAt: _clock());
      if (parsed.title.isNotEmpty) {
        nextSession = parsed;
      }
    }

    final bool changed = nextPermitted != _permitted || nextSession != _session;
    _permitted = nextPermitted;
    _session = nextSession;
    if (changed) {
      notifyListeners();
    }
  }

  Future<bool> playPause() => _channel.playPause();

  Future<bool> skipToNext() => _channel.skipToNext();

  Future<bool> skipToPrevious() => _channel.skipToPrevious();

  Future<bool> openApp() => _channel.openApp();

  @override
  void dispose() {
    _disposed = true;
    _channel.clearHandler();
    super.dispose();
  }
}
