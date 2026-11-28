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

import 'package:flauncher/custom_traversal_policy.dart';
import 'package:flauncher/flauncher_channel.dart';
import 'package:flauncher/models/tv_program.dart';
import 'package:flauncher/providers/marquee_service.dart';
import 'package:flauncher/providers/search_service.dart';
import 'package:flauncher/widgets/ensure_visible.dart';
import 'package:flauncher/widgets/home/glass.dart';
import 'package:flauncher/widgets/home/service_badge_icon.dart';
import 'package:flauncher/widgets/home/tv_artwork_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

const List<LogicalKeyboardKey> _activationKeys = [
  LogicalKeyboardKey.select,
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.gameButtonA,
];

/// Opens the Stremio search modal with a fast zero-blur smoked-glass transition.
Future<void> showSearchModal(
  BuildContext context, {
  SearchService? searchService,
  Future<String?> Function()? onVoiceSearch,
  String? initialQuery,
}) => showGeneralDialog<void>(
  context: context,
  barrierDismissible: true,
  barrierLabel: "Search Stremio",
  barrierColor: const Color(0xCC05070C),
  transitionDuration: const Duration(milliseconds: 180),
  pageBuilder: (context, _, __) => SearchModal(
    searchService: searchService,
    onVoiceSearch: onVoiceSearch,
    initialQuery: initialQuery,
  ),
  transitionBuilder: (context, animation, _, child) {
    final CurvedAnimation curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: curved,
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.97, end: 1.0).animate(curved),
        child: child,
      ),
    );
  },
);

/// 60fps Stremio search modal querying Cinemeta movies & series with both
/// D-pad text input and Android TV remote voice search.
class SearchModal extends StatefulWidget {
  static const Duration debounceDuration = Duration(milliseconds: 280);

  final SearchService? searchService;
  final Future<String?> Function()? onVoiceSearch;
  final String? initialQuery;

  const SearchModal({
    super.key,
    this.searchService,
    this.onVoiceSearch,
    this.initialQuery,
  });

  @override
  State<SearchModal> createState() => _SearchModalState();
}

class _SearchModalState extends State<SearchModal> {
  late final SearchService _searchService;
  final TextEditingController _controller = TextEditingController();
  final FocusNode _inputPillFocusNode = FocusNode(debugLabel: "search-input-pill");
  final FocusNode _textFieldFocusNode = FocusNode(
    debugLabel: "search-text-field",
    canRequestFocus: false,
    skipTraversal: true,
  );
  final FocusNode _clearFocusNode = FocusNode(debugLabel: "search-clear");
  final FocusNode _micFocusNode = FocusNode(debugLabel: "search-mic");

  bool _inputPillFocused = false;
  bool _editing = false;
  bool _listeningVoice = false;
  bool _loading = false;
  String _query = "";
  int _requestId = 0;
  Timer? _debounceTimer;
  CinemetaSearchResults _results = CinemetaSearchResults.empty;

  @override
  void initState() {
    super.initState();
    _searchService = widget.searchService ?? SearchService();
    _textFieldFocusNode.addListener(_onTextFieldFocusChange);
    final String initial = widget.initialQuery?.trim() ?? "";
    if (initial.isNotEmpty) {
      _controller.value = TextEditingValue(
        text: initial,
        selection: TextSelection.collapsed(offset: initial.length),
      );
      _query = initial;
      _loading = true;
      final int requestId = ++_requestId;
      unawaited(_performSearch(initial, requestId));
    }
    _controller.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _textFieldFocusNode.removeListener(_onTextFieldFocusChange);
    _controller.removeListener(_onControllerChanged);
    _controller.dispose();
    _inputPillFocusNode.dispose();
    _textFieldFocusNode.dispose();
    _clearFocusNode.dispose();
    _micFocusNode.dispose();
    super.dispose();
  }

  void _onTextFieldFocusChange() {
    if (!_textFieldFocusNode.hasFocus && _editing) {
      setState(() {
        _editing = false;
        _textFieldFocusNode.canRequestFocus = false;
        _textFieldFocusNode.skipTraversal = true;
      });
    }
  }

  void _onControllerChanged() {
    final String text = _controller.text;
    if (text == _query) {
      return;
    }
    _runQuery(text);
  }

  void _activateTextEditing() {
    setState(() {
      _editing = true;
      _textFieldFocusNode.canRequestFocus = true;
      _textFieldFocusNode.skipTraversal = false;
    });
    _textFieldFocusNode.requestFocus();
    _controller.selection = TextSelection.collapsed(offset: _controller.text.length);
    SystemChannels.textInput.invokeMethod<void>("TextInput.show");
  }

  void _exitTextEditing({bool moveDown = false}) {
    if (_editing) {
      setState(() {
        _editing = false;
        _textFieldFocusNode.canRequestFocus = false;
        _textFieldFocusNode.skipTraversal = true;
      });
    }
    SystemChannels.textInput.invokeMethod<void>("TextInput.hide");
    _inputPillFocusNode.requestFocus();
    if (moveDown) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _inputPillFocusNode.focusInDirection(TraversalDirection.down);
        }
      });
    }
  }

  void _setQueryText(String value, {bool immediate = false}) {
    _controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    _runQuery(value, immediate: immediate);
  }

  void _clearQuery() {
    _debounceTimer?.cancel();
    _requestId++;
    _controller.clear();
    setState(() {
      _query = "";
      _loading = false;
      _results = CinemetaSearchResults.empty;
    });
    _inputPillFocusNode.requestFocus();
  }

  void _runQuery(String rawQuery, {bool immediate = false}) {
    _debounceTimer?.cancel();
    final String trimmed = rawQuery.trim();
    if (trimmed.isEmpty) {
      _requestId++;
      setState(() {
        _query = rawQuery;
        _loading = false;
        _results = CinemetaSearchResults.empty;
      });
      return;
    }

    final int requestId = ++_requestId;
    setState(() {
      _query = rawQuery;
      _loading = true;
    });

    if (immediate) {
      unawaited(_performSearch(trimmed, requestId));
    } else {
      _debounceTimer = Timer(SearchModal.debounceDuration, () => unawaited(_performSearch(trimmed, requestId)));
    }
  }

  Future<void> _performSearch(String trimmed, int requestId) async {
    final CinemetaSearchResults results = await _searchService.searchCinemeta(trimmed);
    if (!mounted || requestId != _requestId) {
      return;
    }
    setState(() {
      _results = results;
      _loading = false;
    });
  }

  Future<void> _startVoiceSearch() async {
    if (_listeningVoice) {
      return;
    }
    setState(() => _listeningVoice = true);
    String? spoken;
    try {
      if (widget.onVoiceSearch != null) {
        spoken = await widget.onVoiceSearch!();
      } else {
        spoken = await _resolveChannel(context).startVoiceSearch();
      }
    } catch (_) {
      spoken = null;
    }
    if (!mounted) {
      return;
    }
    setState(() => _listeningVoice = false);
    if (spoken != null && spoken.trim().isNotEmpty) {
      _setQueryText(spoken.trim(), immediate: true);
      _inputPillFocusNode.requestFocus();
    }
  }

  FLauncherChannel _resolveChannel(BuildContext context) {
    try {
      return Provider.of<FLauncherChannel>(context, listen: false);
    } catch (_) {
      return FLauncherChannel();
    }
  }

  void _close() {
    Navigator.of(context).maybePop();
  }

  void _launchItem(CinemetaItem item) {
    final MarqueeService marqueeService = context.read<MarqueeService>();
    Navigator.of(context).pop();
    unawaited(marqueeService.launch(item.toTvProgram()));
  }

  @override
  Widget build(BuildContext context) {
    final bool hasQuery = _query.trim().isNotEmpty;

    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.escape || event.logicalKey == LogicalKeyboardKey.goBack)) {
          _close();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: FocusTraversalGroup(
        policy: RowByRowTraversalPolicy(),
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 22),
              child: Material(
                color: Colors.transparent,
                child: RepaintBoundary(
                  child: Container(
                    key: const Key("search-modal-surface"),
                    constraints: const BoxConstraints(maxWidth: 920, maxHeight: 520),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xEB121620), Color(0xF5080B12)],
                      ),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: Colors.white.withOpacity(0.16), width: 1),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.65),
                          blurRadius: 36,
                          spreadRadius: 4,
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(21),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildTopBar(hasQuery),
                          Divider(height: 1, color: Colors.white.withOpacity(0.10)),
                          Expanded(
                            child: hasQuery
                                ? _buildResultsContent()
                                : _buildEmptyState(),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(bool hasQuery) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
    child: Row(
      children: [
        Expanded(
          child: Focus(
            key: const Key("search-input-pill"),
            focusNode: _inputPillFocusNode,
            autofocus: true,
            onFocusChange: (focused) => setState(() => _inputPillFocused = focused),
            onKeyEvent: (node, event) {
              if (event is! KeyDownEvent) {
                return KeyEventResult.ignored;
              }
              if (_activationKeys.contains(event.logicalKey)) {
                _activateTextEditing();
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.backspace) {
                if (_controller.text.isNotEmpty) {
                  _setQueryText(_controller.text.substring(0, _controller.text.length - 1));
                }
                return KeyEventResult.handled;
              }
              final String? ch = event.character;
              if (ch != null && ch.isNotEmpty && ch.codeUnitAt(0) >= 32) {
                _setQueryText(_controller.text + ch);
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: GestureDetector(
              onTap: _activateTextEditing,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 130),
                height: 46,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: (_inputPillFocused || _editing)
                      ? Colors.white.withOpacity(0.14)
                      : Colors.white.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: (_inputPillFocused || _editing)
                        ? Colors.white
                        : Colors.white.withOpacity(0.16),
                    width: (_inputPillFocused || _editing) ? 2 : 1,
                  ),
                  boxShadow: (_inputPillFocused || _editing)
                      ? [BoxShadow(color: Colors.white.withOpacity(0.20), blurRadius: 14)]
                      : null,
                ),
                child: Row(
                  children: [
                    ServiceBadgeIcon(
                      packageName: TvProgram.stremioPackage,
                      height: 18,
                      color: Colors.white.withOpacity((_inputPillFocused || _editing) ? 0.95 : 0.72),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Focus(
                        canRequestFocus: false,
                        skipTraversal: true,
                        onKeyEvent: (node, event) {
                          if (_editing && event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowDown) {
                            _exitTextEditing(moveDown: true);
                            return KeyEventResult.handled;
                          }
                          return KeyEventResult.ignored;
                        },
                        child: TextField(
                          key: const Key("search-text-field"),
                          controller: _controller,
                          focusNode: _textFieldFocusNode,
                          textInputAction: TextInputAction.search,
                          onSubmitted: (_) => _exitTextEditing(moveDown: true),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: Colors.white,
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            hintText: _listeningVoice
                                ? "Listening..."
                                : "Search Stremio movies & series...",
                            hintStyle: TextStyle(
                              fontSize: 14.5,
                              color: Colors.white.withOpacity(0.48),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (!_editing && _inputPillFocused && !hasQuery)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          "Select to type",
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w500,
                            color: Colors.white.withOpacity(0.75),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (hasQuery) ...[
          const SizedBox(width: 10),
          FocusGlow(
            key: const Key("search-clear-button"),
            focusNode: _clearFocusNode,
            focusedScale: 1.08,
            onActivate: _clearQuery,
            builder: (context, focused) => AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: focused ? Colors.white : Colors.white.withOpacity(0.10),
                border: Border.all(
                  color: focused ? Colors.white : Colors.white.withOpacity(0.16),
                ),
              ),
              child: Icon(
                Icons.close_rounded,
                size: 20,
                color: focused ? Colors.black : Colors.white.withOpacity(0.88),
              ),
            ),
          ),
        ],
        const SizedBox(width: 10),
        FocusGlow(
          key: const Key("search-mic-button"),
          focusNode: _micFocusNode,
          focusedScale: 1.08,
          onActivate: _startVoiceSearch,
          builder: (context, focused) => AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              color: _listeningVoice
                  ? const Color(0xFFE53935)
                  : (focused ? Colors.white : Colors.white.withOpacity(0.12)),
              border: Border.all(
                color: _listeningVoice
                    ? const Color(0xFFFF8A80)
                    : (focused ? Colors.white : Colors.white.withOpacity(0.18)),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.mic_rounded,
                  size: 19,
                  color: _listeningVoice
                      ? Colors.white
                      : (focused ? Colors.black : Colors.white.withOpacity(0.92)),
                ),
                const SizedBox(width: 6),
                Text(
                  _listeningVoice ? "Listening" : "Voice",
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: _listeningVoice
                        ? Colors.white
                        : (focused ? Colors.black : Colors.white.withOpacity(0.92)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  Widget _buildEmptyState() => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ServiceBadgeIcon(
            packageName: TvProgram.stremioPackage,
            height: 36,
            color: Colors.white.withOpacity(0.28),
          ),
          const SizedBox(height: 14),
          const Text(
            "Search Stremio",
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            "Press Select on the search bar to type, or use Voice to find movies & series",
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              color: Colors.white.withOpacity(0.54),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _buildResultsContent() {
    if (_loading && _results.isEmpty) {
      return Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white70),
            ),
            const SizedBox(width: 12),
            Text(
              "Searching Stremio...",
              style: TextStyle(fontSize: 14, color: Colors.white.withOpacity(0.72)),
            ),
          ],
        ),
      );
    }

    if (_results.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search_off_rounded, size: 38, color: Colors.white.withOpacity(0.32)),
            const SizedBox(height: 12),
            Text(
              'No Stremio results for "${_query.trim()}"',
              style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              "Try another title or press Voice to speak",
              style: TextStyle(fontSize: 12.5, color: Colors.white.withOpacity(0.54)),
            ),
          ],
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 16, 22, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_results.movies.isNotEmpty) ...[
            _SectionHeader(
              title: "Movies",
              count: _results.movies.length,
              loading: _loading,
            ),
            const SizedBox(height: 10),
            _CinemetaRow(
              items: _results.movies,
              onSelect: _launchItem,
            ),
            if (_results.series.isNotEmpty) const SizedBox(height: 18),
          ],
          if (_results.series.isNotEmpty) ...[
            _SectionHeader(
              title: "Series",
              count: _results.series.length,
              loading: _loading && _results.movies.isEmpty,
            ),
            const SizedBox(height: 10),
            _CinemetaRow(
              items: _results.series,
              onSelect: _launchItem,
            ),
          ],
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final int count;
  final bool loading;

  const _SectionHeader({
    required this.title,
    required this.count,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Text(
        title,
        style: const TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.1,
          color: Colors.white,
        ),
      ),
      const SizedBox(width: 8),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.12),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          "$count",
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: Colors.white.withOpacity(0.8),
          ),
        ),
      ),
      const Spacer(),
      if (loading)
        const SizedBox(
          width: 13,
          height: 13,
          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white70),
        ),
    ],
  );
}

class _CinemetaRow extends StatelessWidget {
  final List<CinemetaItem> items;
  final ValueChanged<CinemetaItem> onSelect;

  const _CinemetaRow({required this.items, required this.onSelect});

  @override
  Widget build(BuildContext context) => EnsureVisible(
    alignment: 0.25,
    child: SizedBox(
      height: 174,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 14),
        itemBuilder: (context, index) => _CinemetaCard(
          key: ValueKey("cinemeta-card:${items[index].id}"),
          item: items[index],
          onSelect: () => onSelect(items[index]),
        ),
      ),
    ),
  );
}

class _CinemetaCard extends StatefulWidget {
  static const double cardWidth = 216;
  static const double thumbnailHeight = 122;

  final CinemetaItem item;
  final VoidCallback onSelect;

  const _CinemetaCard({super.key, required this.item, required this.onSelect});

  @override
  State<_CinemetaCard> createState() => _CinemetaCardState();
}

class _CinemetaCardState extends State<_CinemetaCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final CinemetaItem item = widget.item;
    final String? subtitle = item.subtitle;

    return Focus(
      onFocusChange: (focused) {
        setState(() => _focused = focused);
        if (focused) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.15,
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOutCubic,
          );
        }
      },
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent && _activationKeys.contains(event.logicalKey)) {
          widget.onSelect();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onSelect,
        child: SizedBox(
          width: _CinemetaCard.cardWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedScale(
                scale: _focused ? 1.04 : 1.0,
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  height: _CinemetaCard.thumbnailHeight,
                  decoration: BoxDecoration(
                    color: const Color(0xFF181C26),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: _focused ? Colors.white : Colors.white.withOpacity(0.12),
                      width: _focused ? 2.5 : 1,
                    ),
                    boxShadow: _focused
                        ? [BoxShadow(color: Colors.white.withOpacity(0.28), blurRadius: 16, spreadRadius: 1)]
                        : null,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Image(
                          image: TvArtworkImage.forUri(item.backdropUri, maxWidth: 640),
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) {
                            if (item.posterUri != null) {
                              return Image(
                                image: TvArtworkImage.forUri(item.posterUri!, maxWidth: 420),
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => const _CardFallback(),
                              );
                            }
                            return const _CardFallback();
                          },
                        ),
                        const Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          height: 60,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Color(0x00000000), Color(0xCC000000)],
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 10,
                          right: 32,
                          bottom: 8,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 34),
                            child: Align(
                              alignment: Alignment.bottomLeft,
                              child: Image(
                                image: TvArtworkImage.forUri(item.logoUri, maxWidth: 320),
                                fit: BoxFit.contain,
                                alignment: Alignment.bottomLeft,
                                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          right: 7,
                          top: 7,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                            decoration: BoxDecoration(
                              color: const Color(0xC8090C12),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: Colors.white.withOpacity(0.18), width: 0.75),
                            ),
                            child: Text(
                              item.typeLabel,
                              style: const TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: _focused ? Colors.white : Colors.white.withOpacity(0.9),
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: Colors.white.withOpacity(_focused ? 0.78 : 0.56),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CardFallback extends StatelessWidget {
  const _CardFallback();

  @override
  Widget build(BuildContext context) => Container(
    color: const Color(0xFF181C26),
    alignment: Alignment.center,
    child: Icon(Icons.movie_rounded, size: 30, color: Colors.white.withOpacity(0.22)),
  );
}
