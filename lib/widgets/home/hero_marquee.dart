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

import 'package:collection/collection.dart';
import 'package:flauncher/models/tv_program.dart';
import 'package:flauncher/providers/apps_service.dart';
import 'package:flauncher/providers/marquee_service.dart';
import 'package:flauncher/widgets/home/glass.dart';
import 'package:flauncher/widgets/home/service_badge_icon.dart';
import 'package:flauncher/widgets/home/tv_artwork_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';
import 'package:provider/provider.dart';

const _shadows = [Shadow(color: Colors.black54, blurRadius: 12, offset: Offset(0, 2))];

String appNameFor(BuildContext context, String packageName, {String? fallback}) =>
    context.read<AppsService>().applications.firstWhereOrNull((app) => app.packageName == packageName)?.name
        ?? (fallback?.isNotEmpty == true ? fallback! : packageName);

/// Full-bleed crossfading atmospheric artwork of the current marquee item,
/// heavily darkened with legibility scrims for the search-first homepage.
class HeroBackdrop extends StatelessWidget {
  final double artworkOpacity;

  const HeroBackdrop({super.key, this.artworkOpacity = 0.30});

  @override
  Widget build(BuildContext context) {
    final MarqueeService marquee = context.watch<MarqueeService>();
    final TvProgram? program = marquee.current;

    if (program != null) {
      if (program.logoUri != null) {
        precacheImage(TvArtworkImage.forUri(program.logoUri!, maxWidth: 840), context, onError: (_, __) {});
      }
      final List<TvProgram> items = marquee.items;
      if (items.isNotEmpty) {
        final TvProgram upcoming = items[(marquee.currentIndex + 1) % items.length];
        if (upcoming.backdropUri != null) {
          precacheImage(TvArtworkImage.forUri(upcoming.backdropUri!, maxWidth: 960), context, onError: (_, __) {});
        }
        if (upcoming.logoUri != null) {
          precacheImage(TvArtworkImage.forUri(upcoming.logoUri!, maxWidth: 840), context, onError: (_, __) {});
        }
      }
    }

    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Color(0xFF07090F)),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 900),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            layoutBuilder: (current, previous) =>
                Stack(fit: StackFit.expand, children: [...previous, if (current != null) current]),
            child: program == null || program.backdropUri == null
                ? const SizedBox.expand(key: ValueKey("no-backdrop"))
                : Image(
                    key: ValueKey(program.backdropUri),
                    image: TvArtworkImage.forUri(program.backdropUri!, maxWidth: 960),
                    fit: BoxFit.cover,
                    alignment: Alignment.center,
                    errorBuilder: (_, __, ___) => const SizedBox.expand(),
                    frameBuilder: (context, child, frame, wasSynchronouslyLoaded) => AnimatedOpacity(
                      opacity: frame == null ? 0 : artworkOpacity,
                      duration: const Duration(milliseconds: 500),
                      child: child,
                    ),
                  ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0, -0.25),
                radius: 1.15,
                colors: [Color(0x55080B12), Color(0xCC06080D), Color(0xEB05070B)],
                stops: [0.0, 0.62, 1.0],
              ),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [Color(0xF205070B), Color(0x9906080D), Color(0x3306080D)],
                stops: [0.0, 0.42, 1.0],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Left-hand metadata stack and focusable "watch" control for the current marquee item.
class HeroDetails extends StatelessWidget {
  final FocusNode focusNode;

  const HeroDetails({super.key, required this.focusNode});

  @override
  Widget build(BuildContext context) {
    final MarqueeService marquee = context.watch<MarqueeService>();
    final AppLocalizations localizations = AppLocalizations.of(context)!;
    final TvProgram? program = marquee.current;

    if (!marquee.enabled) {
      return const SizedBox();
    }

    if (program == null) {
      return _placeholder(context, marquee, localizations);
    }

    final String appName = appNameFor(context, program.packageName, fallback: program.channelName);
    final String? contextLabel = program.kind == TvProgramKind.watchNext
        ? localizations.watchNext
        : (program.channelName?.isNotEmpty ?? false) &&
                program.channelName!.toLowerCase() != appName.toLowerCase()
            ? program.channelName
            : null;

    return RepaintBoundary(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedSwitcher(
          duration: const Duration(milliseconds: 500),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(animation),
              child: child,
            ),
          ),
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.topLeft,
            children: [...previous, if (current != null) current],
          ),
          child: _ProgramInfo(
            key: ValueKey("${program.sourceId}#${program.id}"),
            program: program,
            contextLabel: contextLabel,
          ),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            FocusGlow(
              focusNode: focusNode,
              onActivate: () => marquee.launch(program),
              onKeyEvent: (event) {
                if (event is KeyDownEvent || event is KeyRepeatEvent) {
                  if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                    marquee.next();
                    return KeyEventResult.handled;
                  }
                  if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                    marquee.previous();
                    return KeyEventResult.handled;
                  }
                }
                return KeyEventResult.ignored;
              },
              builder: (context, focused) => _WatchPill(label: localizations.watchOn(appName), focused: focused),
            ),
            const SizedBox(width: 18),
            ListenableBuilder(
              listenable: focusNode,
              builder: (context, _) => _PageIndicator(
                count: marquee.items.length,
                index: marquee.currentIndex,
                showArrows: focusNode.hasFocus,
              ),
            ),
          ],
        ),
      ],
      ),
    );
  }

  Widget _placeholder(BuildContext context, MarqueeService marquee, AppLocalizations localizations) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(localizations.marqueeEmptyTitle,
        style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: Colors.white, shadows: _shadows)),
      const SizedBox(height: 8),
      Text(
        marquee.hasPermission ? localizations.marqueeEmptyMessage : localizations.marqueePermissionMessage,
        style: TextStyle(fontSize: 13, height: 1.4, color: Colors.white.withOpacity(0.7), shadows: _shadows),
      ),
      if (!marquee.hasPermission) ...[
        const SizedBox(height: 16),
        FocusGlow(
          focusNode: focusNode,
          onActivate: marquee.requestPermission,
          builder: (context, focused) => _WatchPill(label: localizations.allowAccess, focused: focused, icon: Icons.lock_open),
        ),
      ],
    ],
  );
}

class _ProgramInfo extends StatelessWidget {
  final TvProgram program;
  final String? contextLabel;

  const _ProgramInfo({super.key, required this.program, required this.contextLabel});

  @override
  Widget build(BuildContext context) {
    final List<String> metadata = program.metadata;
    final TextStyle labelStyle = TextStyle(
      fontSize: 11,
      letterSpacing: 1.8,
      fontWeight: FontWeight.w500,
      color: Colors.white.withOpacity(0.72),
      shadows: _shadows,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            ServiceBadgeIcon(
              packageName: program.packageName,
              height: 22,
              color: Colors.white.withOpacity(0.92),
            ),
            if (contextLabel != null) ...[
              const SizedBox(width: 10),
              Container(
                width: 3,
                height: 3,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.45),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  contextLabel!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: labelStyle.copyWith(
                    fontSize: 11.5,
                    letterSpacing: 1.2,
                    color: Colors.white.withOpacity(0.72),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 14),
        _TitleClearlogo(program: program),
        if (program.episodeTitle != null) ...[
          const SizedBox(height: 8),
          Text(program.episodeTitle!, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: Colors.white.withOpacity(0.9), shadows: _shadows)),
        ],
        if (metadata.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(metadata.join("    ").toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: labelStyle),
        ],
        if (program.progress != null) ...[
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: SizedBox(
              width: 180,
              height: 3,
              child: LinearProgressIndicator(
                value: program.progress,
                backgroundColor: Colors.white.withOpacity(0.25),
                valueColor: const AlwaysStoppedAnimation(Colors.white),
              ),
            ),
          ),
        ],
        if (program.reviewRating != null) ...[
          const SizedBox(height: 8),
          Text(program.reviewRating!,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white, shadows: _shadows)),
        ],
        if (program.description != null) ...[
          const SizedBox(height: 10),
          Text(
            program.description!,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, height: 1.4, color: Colors.white.withOpacity(0.7), shadows: _shadows),
          ),
        ],
      ],
    );
  }
}

class _TitleClearlogo extends StatelessWidget {
  final TvProgram program;

  const _TitleClearlogo({required this.program});

  Widget _titleText() => Text(
    program.title,
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    style: const TextStyle(
      fontSize: 34,
      height: 1.08,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.4,
      color: Colors.white,
      shadows: _shadows,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final String? logoUri = program.logoUri;
    if (logoUri == null) {
      return _titleText();
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 88, maxWidth: 420),
      child: Image(
        key: ValueKey(logoUri),
        image: TvArtworkImage.forUri(logoUri, maxWidth: 840),
        fit: BoxFit.contain,
        alignment: Alignment.centerLeft,
        errorBuilder: (_, __, ___) => _titleText(),
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (wasSynchronouslyLoaded || frame != null) {
            return child;
          }
          return _titleText();
        },
      ),
    );
  }
}

class _WatchPill extends StatelessWidget {
  final String label;
  final bool focused;
  final IconData icon;

  const _WatchPill({required this.label, required this.focused, this.icon = Icons.play_arrow_rounded});

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 120),
    padding: const EdgeInsets.fromLTRB(14, 8, 18, 8),
    decoration: BoxDecoration(
      color: focused ? Colors.white : const Color(0xB8141821),
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: Colors.white.withOpacity(focused ? 1 : 0.22)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 20, color: focused ? Colors.black : Colors.white),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          color: focused ? Colors.black : Colors.white,
        )),
      ],
    ),
  );
}

class _PageIndicator extends StatelessWidget {
  static const int _maxDots = 12;

  final int count;
  final int index;
  final bool showArrows;

  const _PageIndicator({required this.count, required this.index, required this.showArrows});

  @override
  Widget build(BuildContext context) {
    if (count < 2) {
      return const SizedBox();
    }

    final int dots = count > _maxDots ? _maxDots : count;
    final int activeDot = count > _maxDots ? (index * _maxDots) ~/ count : index;
    final Color arrowColor = Colors.white.withOpacity(showArrows ? 0.85 : 0.0);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.chevron_left, size: 18, color: arrowColor),
        for (int i = 0; i < dots; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            margin: const EdgeInsets.symmetric(horizontal: 3),
            width: i == activeDot ? 16 : 5,
            height: 5,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(i == activeDot ? 0.95 : 0.35),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        Icon(Icons.chevron_right, size: 18, color: arrowColor),
      ],
    );
  }
}
