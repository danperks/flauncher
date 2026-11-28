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

import 'package:flauncher/models/tv_program.dart';
import 'package:flauncher/widgets/home/glass.dart';
import 'package:flauncher/widgets/home/service_badge_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Primary centered search bar + adjacent voice mic button on Page 1.
/// Zero-blur smoked glass tuned for 60fps TV rendering.
class HeroSearchBar extends StatelessWidget {
  static const double totalWidth = 480;
  static const double barHeight = 52;

  final FocusNode searchFocusNode;
  final FocusNode voiceSearchFocusNode;
  final VoidCallback onSearch;
  final VoidCallback onVoiceSearch;
  final bool Function()? onArrowDown;
  final bool listeningVoice;

  const HeroSearchBar({
    super.key,
    required this.searchFocusNode,
    required this.voiceSearchFocusNode,
    required this.onSearch,
    required this.onVoiceSearch,
    this.onArrowDown,
    this.listeningVoice = false,
  });

  KeyEventResult _handleKeyEvent(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.arrowDown &&
        onArrowDown != null &&
        onArrowDown!()) {
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: SizedBox(
      width: totalWidth,
      height: barHeight,
      child: Row(
        children: [
          Expanded(
            child: FocusGlow(
              key: const Key("hero-search-pill"),
              focusNode: searchFocusNode,
              autofocus: true,
              borderRadius: 999,
              focusedScale: 1.03,
              onActivate: onSearch,
              onKeyEvent: _handleKeyEvent,
              builder: (context, focused) => AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
                height: barHeight,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: focused
                        ? const [Color(0xE81C2230), Color(0xF2101520)]
                        : const [Color(0xC4141821), Color(0xD90B0E14)],
                  ),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: focused ? Colors.white : Colors.white.withOpacity(0.18),
                    width: focused ? 2.0 : 1.0,
                  ),
                ),
                child: Row(
                  children: [
                    ServiceBadgeIcon(
                      packageName: TvProgram.stremioPackage,
                      height: 20,
                      color: Colors.white.withOpacity(focused ? 0.98 : 0.78),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        "Search movies & series on Stremio...",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: focused ? FontWeight.w600 : FontWeight.w500,
                          letterSpacing: 0.1,
                          color: Colors.white.withOpacity(focused ? 0.95 : 0.68),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Icon(
                      Icons.search_rounded,
                      size: 21,
                      color: Colors.white.withOpacity(focused ? 0.96 : 0.68),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          FocusGlow(
            key: const Key("hero-voice-search-button"),
            focusNode: voiceSearchFocusNode,
            borderRadius: 999,
            focusedScale: 1.08,
            onActivate: onVoiceSearch,
            onKeyEvent: _handleKeyEvent,
            builder: (context, focused) => AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOutCubic,
              width: barHeight,
              height: barHeight,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: listeningVoice
                    ? const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFFE53935), Color(0xFFB71C1C)],
                      )
                    : LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: focused
                            ? const [Color(0xFFFFFFFF), Color(0xFFE8ECF2)]
                            : const [Color(0xC4141821), Color(0xD90B0E14)],
                      ),
                border: Border.all(
                  color: listeningVoice
                      ? const Color(0xFFFF8A80)
                      : (focused ? Colors.white : Colors.white.withOpacity(0.18)),
                  width: focused ? 2.0 : 1.0,
                ),
              ),
              child: Icon(
                Icons.mic_rounded,
                size: 22,
                color: listeningVoice
                    ? Colors.white
                    : (focused ? Colors.black : Colors.white.withOpacity(0.88)),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
