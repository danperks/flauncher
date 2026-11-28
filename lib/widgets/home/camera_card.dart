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

import 'dart:ui';

import 'package:flauncher/providers/settings_service.dart';
import 'package:flauncher/widgets/home/glass.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';
import 'package:provider/provider.dart';

enum CameraStreamState { connecting, playing, error }

/// Native Media3 RTSP video surface backed by a Flutter SurfaceTexture.
class RtspVideoView extends StatefulWidget {
  final String url;
  final bool paused;
  final String resizeMode;
  final ValueChanged<CameraStreamState>? onStateChanged;

  const RtspVideoView({
    super.key,
    required this.url,
    this.paused = false,
    this.resizeMode = "zoom",
    this.onStateChanged,
  });

  @override
  State<RtspVideoView> createState() => _RtspVideoViewState();
}

class _RtspPlayerChannel {
  static const MethodChannel _channel = MethodChannel("me.efesser.flauncher/rtsp_player");
  static final Map<int, void Function(CameraStreamState)> _stateListeners = {};
  static final Map<int, void Function(double, double)> _sizeListeners = {};
  static bool _initialized = false;

  static void _ensureInitialized() {
    if (_initialized) {
      return;
    }
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      final Map<dynamic, dynamic>? args = call.arguments as Map<dynamic, dynamic>?;
      final int? id = (args?["textureId"] as num?)?.toInt();
      if (id == null) {
        return;
      }
      if (call.method == "onStateChanged") {
        final state = switch (args?["state"]) {
          "playing" => CameraStreamState.playing,
          "error" => CameraStreamState.error,
          _ => CameraStreamState.connecting,
        };
        _stateListeners[id]?.call(state);
      } else if (call.method == "onVideoSizeChanged") {
        final double width = ((args?["width"] as num?)?.toDouble() ?? 0);
        final double height = ((args?["height"] as num?)?.toDouble() ?? 0);
        if (width > 0 && height > 0) {
          _sizeListeners[id]?.call(width, height);
        }
      }
    });
  }

  static Future<int?> create(String url, bool paused) async {
    _ensureInitialized();
    final num? id = await _channel.invokeMethod<num>("create", {
      "url": url,
      "paused": paused,
    });
    return id?.toInt();
  }

  static void register(
    int id, {
    required void Function(CameraStreamState) onState,
    required void Function(double, double) onSize,
  }) {
    _stateListeners[id] = onState;
    _sizeListeners[id] = onSize;
  }

  static void unregister(int id) {
    _stateListeners.remove(id);
    _sizeListeners.remove(id);
  }

  static Future<void> setPaused(int id, bool paused) async {
    await _channel.invokeMethod("setPaused", {"textureId": id, "paused": paused});
  }

  static Future<void> setUrl(int id, String url) async {
    await _channel.invokeMethod("setUrl", {"textureId": id, "url": url});
  }

  static Future<void> dispose(int id) async {
    unregister(id);
    await _channel.invokeMethod("dispose", {"textureId": id});
  }
}

class _RtspVideoViewState extends State<RtspVideoView> {
  int? _textureId;
  double _videoWidth = 16;
  double _videoHeight = 9;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    if (defaultTargetPlatform == TargetPlatform.android) {
      _initTexture();
    }
  }

  Future<void> _initTexture() async {
    try {
      final int? id = await _RtspPlayerChannel.create(widget.url, widget.paused);
      if (id == null) {
        return;
      }
      if (_disposed || !mounted) {
        await _RtspPlayerChannel.dispose(id);
        return;
      }
      _RtspPlayerChannel.register(
        id,
        onState: (state) {
          if (mounted) {
            widget.onStateChanged?.call(state);
          }
        },
        onSize: (w, h) {
          if (mounted && (w != _videoWidth || h != _videoHeight)) {
            setState(() {
              _videoWidth = w;
              _videoHeight = h;
            });
          }
        },
      );
      setState(() => _textureId = id);
    } catch (_) {
      if (mounted) {
        widget.onStateChanged?.call(CameraStreamState.error);
      }
    }
  }

  @override
  void didUpdateWidget(covariant RtspVideoView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final int? id = _textureId;
    if (id == null) {
      return;
    }
    if (oldWidget.url != widget.url) {
      _RtspPlayerChannel.setUrl(id, widget.url);
    }
    if (oldWidget.paused != widget.paused) {
      _RtspPlayerChannel.setPaused(id, widget.paused);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    final int? id = _textureId;
    _textureId = null;
    if (id != null) {
      _RtspPlayerChannel.dispose(id);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final int? id = _textureId;
    if (defaultTargetPlatform != TargetPlatform.android || id == null) {
      return const ColoredBox(color: Colors.black);
    }

    return ColoredBox(
      color: Colors.black,
      child: FittedBox(
        fit: widget.resizeMode == "fit" ? BoxFit.contain : BoxFit.cover,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(
          width: _videoWidth,
          height: _videoHeight,
          child: Texture(textureId: id),
        ),
      ),
    );
  }
}

/// Sleek translucent 16:9 live RTSP camera preview card for the right side of Page 1.
/// Hides itself cleanly when disabled or when no camera URL is configured.
class CameraCard extends StatefulWidget {
  static const double cardWidth = 268;
  static const double compactCardWidth = 240;
  static const double borderRadius = 16;

  final FocusNode focusNode;
  final bool paused;
  final bool compact;

  const CameraCard({
    super.key,
    required this.focusNode,
    required this.paused,
    this.compact = false,
  });

  @override
  State<CameraCard> createState() => _CameraCardState();
}

class _CameraCardState extends State<CameraCard> with WidgetsBindingObserver {
  CameraStreamState _streamState = CameraStreamState.connecting;
  bool _fullscreenOpen = false;
  bool _appPaused = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final bool paused = state != AppLifecycleState.resumed;
    if (paused != _appPaused && mounted) {
      setState(() => _appPaused = paused);
    }
  }

  Future<void> _openFullscreen(BuildContext context, String url, String label) async {
    if (_fullscreenOpen) {
      return;
    }
    setState(() => _fullscreenOpen = true);
    try {
      await showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: label,
        barrierColor: Colors.black.withOpacity(0.94),
        transitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (dialogContext, _, __) => _FullscreenCameraModal(url: url, label: label),
      );
    } finally {
      if (mounted) {
        setState(() {
          _fullscreenOpen = false;
          _streamState = CameraStreamState.connecting;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) =>
      Selector<SettingsService, ({bool show, String url, String label})>(
        selector: (_, settings) => (
          show: settings.showCameraWidget,
          url: settings.cameraUrl,
          label: settings.cameraLabel,
        ),
        builder: (context, config, _) {
          if (!config.show) {
            return const SizedBox.shrink();
          }

          final bool effectivePaused = widget.paused || _fullscreenOpen || _appPaused;
          final AppLocalizations? localizations = AppLocalizations.of(context);

          return FocusGlow(
            focusNode: widget.focusNode,
            borderRadius: CameraCard.borderRadius,
            focusedScale: 1.04,
            onActivate: () => _openFullscreen(context, config.url, config.label),
            builder: (context, focused) => AnimatedContainer(
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              width: widget.compact ? CameraCard.compactCardWidth : CameraCard.cardWidth,
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.55),
                    borderRadius: BorderRadius.circular(CameraCard.borderRadius),
                    border: Border.all(
                      color: focused ? Colors.white : Colors.white.withOpacity(0.18),
                      width: focused ? 2.0 : 1.0,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(CameraCard.borderRadius - 1.5),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        RtspVideoView(
                          key: ValueKey(config.url),
                          url: config.url,
                          paused: effectivePaused,
                          resizeMode: "zoom",
                          onStateChanged: (state) {
                            if (mounted && _streamState != state) {
                              setState(() => _streamState = state);
                            }
                          },
                        ),
                        if (_streamState != CameraStreamState.playing)
                          Container(
                            color: Colors.black.withOpacity(0.45),
                            alignment: Alignment.center,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white70,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _streamState == CameraStreamState.error
                                      ? (localizations?.cameraReconnecting ?? "Reconnecting...")
                                      : (localizations?.cameraConnecting ?? "Connecting..."),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                    color: Colors.white.withOpacity(0.85),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        const Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          height: 52,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.bottomCenter,
                                  end: Alignment.topCenter,
                                  colors: [Color(0xC0000000), Color(0x00000000)],
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 10,
                          bottom: 8,
                          right: 10,
                          child: Row(
                            children: [
                              _LiveLabelPill(label: config.label, state: _streamState),
                              const Spacer(),
                              if (focused)
                                Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withOpacity(0.92),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.open_in_full_rounded,
                                    size: 12,
                                    color: Colors.black,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
}

class _LiveLabelPill extends StatelessWidget {
  final String label;
  final CameraStreamState state;

  const _LiveLabelPill({required this.label, required this.state});

  @override
  Widget build(BuildContext context) {
    final Color dotColor = switch (state) {
      CameraStreamState.playing => const Color(0xFF4ADE80),
      CameraStreamState.connecting => const Color(0xFFFBBF24),
      CameraStreamState.error => const Color(0xFFF87171),
    };

    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.52),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white.withOpacity(0.16), width: 0.8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 6.5,
                height: 6.5,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: dotColor.withOpacity(0.7), blurRadius: 6)],
                ),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.2,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FullscreenCameraModal extends StatefulWidget {
  final String url;
  final String label;

  const _FullscreenCameraModal({required this.url, required this.label});

  @override
  State<_FullscreenCameraModal> createState() => _FullscreenCameraModalState();
}

class _FullscreenCameraModalState extends State<_FullscreenCameraModal> {
  static const _closeKeys = [
    LogicalKeyboardKey.goBack,
    LogicalKeyboardKey.escape,
    LogicalKeyboardKey.gameButtonB,
    LogicalKeyboardKey.select,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.gameButtonA,
  ];

  CameraStreamState _streamState = CameraStreamState.connecting;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations? localizations = AppLocalizations.of(context);

    return Material(
      color: Colors.black,
      child: Focus(
        autofocus: true,
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent && _closeKeys.contains(event.logicalKey)) {
            Navigator.of(context).pop();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.of(context).pop(),
          child: Stack(
            fit: StackFit.expand,
            children: [
              RtspVideoView(
                url: widget.url,
                paused: false,
                resizeMode: "fit",
                onStateChanged: (state) {
                  if (mounted && _streamState != state) {
                    setState(() => _streamState = state);
                  }
                },
              ),
              if (_streamState != CameraStreamState.playing)
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(color: Colors.white70),
                      const SizedBox(height: 12),
                      Text(
                        _streamState == CameraStreamState.error
                            ? (localizations?.cameraReconnecting ?? "Reconnecting...")
                            : (localizations?.cameraConnecting ?? "Connecting..."),
                        style: const TextStyle(color: Colors.white70, fontSize: 15),
                      ),
                    ],
                  ),
                ),
              Positioned(
                top: 24,
                left: 28,
                child: _LiveLabelPill(label: widget.label, state: _streamState),
              ),
              Positioned(
                bottom: 20,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.55),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: Colors.white.withOpacity(0.14)),
                    ),
                    child: Text(
                      localizations?.cameraCloseHint ?? "Press Back or Select to close",
                      style: TextStyle(color: Colors.white.withOpacity(0.78), fontSize: 12),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
