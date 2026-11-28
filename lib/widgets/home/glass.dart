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

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _activationKeys = [LogicalKeyboardKey.select, LogicalKeyboardKey.enter, LogicalKeyboardKey.gameButtonA];

class GlassPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;

  const GlassPanel({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.borderRadius = 18,
  });

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(borderRadius),
    child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(0.38),
          borderRadius: BorderRadius.circular(borderRadius),
          border: Border.all(color: Colors.white.withOpacity(0.16), width: 1),
        ),
        child: child,
      ),
    ),
  );
}

/// A focusable control with a scale + white glow focus state, driven by the D-pad.
class FocusGlow extends StatefulWidget {
  final Widget Function(BuildContext context, bool focused) builder;
  final VoidCallback? onActivate;
  final KeyEventResult Function(KeyEvent event)? onKeyEvent;
  final FocusNode? focusNode;
  final bool autofocus;
  final double borderRadius;
  final double focusedScale;

  const FocusGlow({
    super.key,
    required this.builder,
    this.onActivate,
    this.onKeyEvent,
    this.focusNode,
    this.autofocus = false,
    this.borderRadius = 999,
    this.focusedScale = 1.06,
  });

  @override
  State<FocusGlow> createState() => _FocusGlowState();
}

class _FocusGlowState extends State<FocusGlow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: widget.focusNode,
    autofocus: widget.autofocus,
    onFocusChange: (focused) => setState(() => _focused = focused),
    onKeyEvent: (node, event) {
      if (event is KeyDownEvent && _activationKeys.contains(event.logicalKey) && widget.onActivate != null) {
        widget.onActivate!();
        return KeyEventResult.handled;
      }
      return widget.onKeyEvent?.call(event) ?? KeyEventResult.ignored;
    },
    child: GestureDetector(
      onTap: widget.onActivate,
      child: AnimatedScale(
        scale: _focused ? widget.focusedScale : 1.0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.borderRadius),
            boxShadow: [
              if (_focused) BoxShadow(color: Colors.white.withOpacity(0.35), blurRadius: 18, spreadRadius: 1),
            ],
          ),
          child: widget.builder(context, _focused),
        ),
      ),
    ),
  );
}
