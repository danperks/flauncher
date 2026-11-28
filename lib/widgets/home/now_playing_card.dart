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
import 'package:flauncher/providers/now_playing_service.dart';
import 'package:flauncher/widgets/home/glass.dart';
import 'package:flauncher/widgets/home/service_badge_icon.dart';
import 'package:flauncher/widgets/home/tv_artwork_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// Translucent frosted-glass Now Playing card driven by Android's MediaSessionManager.
/// Renders only when an active playing/paused session with a title exists.
class NowPlayingCard extends StatelessWidget {
  static const double cardWidth = 242;
  static const double cardHeight = 164;
  static const double borderRadius = 16;
  static const double artSize = 54;

  final DateTime Function()? clock;

  const NowPlayingCard({super.key, this.clock});

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: Selector<NowPlayingService, NowPlayingSession?>(
          selector: (_, service) => service.hasSession ? service.session : null,
          builder: (context, session, _) => AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment.centerLeft,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: session == null
                  ? const SizedBox.shrink(key: ValueKey("now-playing-empty"))
                  : _NowPlayingGlassBody(
                      key: const ValueKey("now-playing-active"),
                      session: session,
                      clock: clock ?? DateTime.now,
                    ),
            ),
          ),
        ),
      );
}

class _NowPlayingGlassBody extends StatelessWidget {
  final NowPlayingSession session;
  final DateTime Function() clock;

  const _NowPlayingGlassBody({
    super.key,
    required this.session,
    required this.clock,
  });

  @override
  Widget build(BuildContext context) {
    final NowPlayingService service = context.read<NowPlayingService>();
    final String subtitle = session.subtitle;

    return SizedBox(
      width: NowPlayingCard.cardWidth,
      height: NowPlayingCard.cardHeight,
      child: GlassPanel(
        borderRadius: NowPlayingCard.borderRadius,
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _AlbumArtwork(session: session),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          ServiceBadgeIcon(
                            packageName: session.packageName,
                            height: 11.5,
                            color: Colors.white.withOpacity(0.86),
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              session.appName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w500,
                                height: 1.15,
                                color: Colors.white.withOpacity(0.76),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        session.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          height: 1.18,
                          letterSpacing: -0.1,
                          color: Colors.white,
                        ),
                      ),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w400,
                            height: 1.2,
                            color: Colors.white.withOpacity(0.68),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const Spacer(),
            _LiveProgressBar(session: session, clock: clock),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _ControlButton(
                  key: const Key("now-playing-prev"),
                  icon: Icons.skip_previous_rounded,
                  iconSize: 17,
                  semanticsLabel: "Previous",
                  onActivate: service.skipToPrevious,
                ),
                _ControlButton(
                  key: const Key("now-playing-play-pause"),
                  icon: session.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  iconSize: 19,
                  semanticsLabel: session.isPlaying ? "Pause" : "Play",
                  onActivate: service.playPause,
                ),
                _ControlButton(
                  key: const Key("now-playing-next"),
                  icon: Icons.skip_next_rounded,
                  iconSize: 17,
                  semanticsLabel: "Next",
                  onActivate: service.skipToNext,
                ),
                _ControlButton(
                  key: const Key("now-playing-open"),
                  icon: Icons.open_in_new_rounded,
                  iconSize: 15,
                  semanticsLabel: "Open app",
                  onActivate: service.openApp,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AlbumArtwork extends StatelessWidget {
  final NowPlayingSession session;

  const _AlbumArtwork({required this.session});

  @override
  Widget build(BuildContext context) {
    Widget content = _fallbackArt();
    if (session.artUri != null) {
      content = Image(
        key: ValueKey("uri:${session.artworkKey}"),
        image: TvArtworkImage.forUri(session.artUri!, maxWidth: 256),
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => _bytesOrFallback(),
      );
    } else if (session.artBytes != null) {
      content = _bytesOrFallback();
    }

    return Container(
      width: NowPlayingCard.artSize,
      height: NowPlayingCard.artSize,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withOpacity(0.14), width: 0.8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.35),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(9.2),
        child: content,
      ),
    );
  }

  Widget _bytesOrFallback() {
    if (session.artBytes == null) {
      return _fallbackArt();
    }
    return Image.memory(
      session.artBytes!,
      key: ValueKey("bytes:${session.artworkKey}"),
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => _fallbackArt(),
    );
  }

  Widget _fallbackArt() => Container(
        key: const Key("now-playing-art-fallback"),
        color: Colors.white.withOpacity(0.10),
        alignment: Alignment.center,
        child: Icon(
          Icons.music_note_rounded,
          size: 28,
          color: Colors.white.withOpacity(0.72),
        ),
      );
}

class _LiveProgressBar extends StatefulWidget {
  final NowPlayingSession session;
  final DateTime Function() clock;

  const _LiveProgressBar({required this.session, required this.clock});

  @override
  State<_LiveProgressBar> createState() => _LiveProgressBarState();
}

class _LiveProgressBarState extends State<_LiveProgressBar> {
  Timer? _progressTimer;

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant _LiveProgressBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTimer();
  }

  void _syncTimer() {
    final bool shouldTick = widget.session.isPlaying && widget.session.durationMs > 0;
    if (shouldTick && _progressTimer == null) {
      _progressTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) {
          setState(() {});
        }
      });
    } else if (!shouldTick && _progressTimer != null) {
      _progressTimer?.cancel();
      _progressTimer = null;
    }
  }

  @override
  void dispose() {
    _progressTimer?.cancel();
    _progressTimer = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double progress = widget.session.progressAt(widget.clock()).clamp(0.0, 1.0);
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: Container(
          key: const Key("now-playing-progress"),
          height: 2.5,
          width: double.infinity,
          color: Colors.white.withOpacity(0.20),
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: progress,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.92),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ControlButton extends StatelessWidget {
  final IconData icon;
  final double iconSize;
  final String semanticsLabel;
  final VoidCallback onActivate;

  const _ControlButton({
    super.key,
    required this.icon,
    required this.iconSize,
    required this.semanticsLabel,
    required this.onActivate,
  });

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: semanticsLabel,
        child: FocusGlow(
          borderRadius: 999,
          focusedScale: 1.15,
          onActivate: onActivate,
          builder: (context, focused) => AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            height: 24,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              color: focused ? Colors.white : Colors.transparent,
            ),
            child: Icon(
              icon,
              size: iconSize,
              color: focused ? Colors.black : Colors.white.withOpacity(0.86),
            ),
          ),
        ),
      );
}
