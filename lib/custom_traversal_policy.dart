import 'dart:math';

import 'package:flutter/material.dart';

/// Focus traversal policy designed for TV D-pad navigation across both Page 1's
/// asymmetric hero/right-column/dock layout and Page 2's horizontal rows/grids.
class RowByRowTraversalPolicy extends FocusTraversalPolicy {
  @override
  Iterable<FocusNode> sortDescendants(Iterable<FocusNode> descendants, FocusNode currentNode) => descendants;

  @override
  FocusNode? findFirstFocusInDirection(FocusNode currentNode, TraversalDirection direction) {
    final FocusScopeNode? scope = currentNode.nearestScope;
    if (scope == null) {
      return null;
    }
    final List<CandidateNode> valid = [];
    for (final FocusNode node in scope.traversalDescendants) {
      if (!node.canRequestFocus || node.skipTraversal) {
        continue;
      }
      final CandidateNode? candidate = CandidateNode.tryCreate(node);
      if (candidate != null) {
        valid.add(candidate);
      }
    }
    if (valid.isEmpty) {
      return null;
    }
    valid.sort((a, b) {
      switch (direction) {
        case TraversalDirection.up:
          return b.centerY.compareTo(a.centerY);
        case TraversalDirection.down:
          return a.centerY.compareTo(b.centerY);
        case TraversalDirection.left:
          return b.centerX.compareTo(a.centerX);
        case TraversalDirection.right:
          return a.centerX.compareTo(b.centerX);
      }
    });
    return valid.first.node;
  }

  @override
  bool inDirection(FocusNode currentNode, TraversalDirection direction) {
    final FocusScopeNode? scope = currentNode.nearestScope;
    if (scope == null) {
      return false;
    }

    final CandidateNode? from = CandidateNode.tryCreate(currentNode);
    if (from == null) {
      return false;
    }

    final Rect? scopeRect = safeNodeRect(scope);
    final List<CandidateNode> validNodes = [];
    for (final FocusNode node in scope.traversalDescendants) {
      if (node == currentNode || !node.canRequestFocus || node.skipTraversal) {
        continue;
      }
      final CandidateNode? candidate = CandidateNode.tryCreate(node);
      if (candidate != null) {
        validNodes.add(candidate);
      }
    }

    final NodeSearcher searcher = NodeSearcher(direction, scopeRect: scopeRect);
    final FocusNode? nextNode = searcher.findNext(validNodes, from);
    if (nextNode == null) {
      return false;
    }
    nextNode.requestFocus();
    return true;
  }
}

/// Safely reads a [FocusNode]'s global bounding rect, returning `null` if the
/// node is unmounted, has no attached laid-out [RenderBox], or has a non-finite
/// or empty rect.
Rect? safeNodeRect(FocusNode node) {
  final BuildContext? context = node.context;
  if (context == null || !context.mounted) {
    return null;
  }
  final RenderObject? renderObject = context.findRenderObject();
  if (renderObject is! RenderBox || !renderObject.attached || !renderObject.hasSize) {
    return null;
  }
  try {
    final Rect rect = node.rect;
    if (!rect.isFinite || rect.isEmpty) {
      return null;
    }
    return rect;
  } catch (_) {
    return null;
  }
}

class NodeSearcher {
  static const double _sameRowTolerance = 20.0;
  static const double _sameColumnTolerance = 240.0;
  static const double _horizontalConeMaxSlope = 0.65;

  final TraversalDirection directionToSearch;
  final Rect? scopeRect;

  NodeSearcher(this.directionToSearch, {this.scopeRect});

  FocusNode? findNext(List<CandidateNode> allNodes, CandidateNode from) {
    if (allNodes.isEmpty) {
      return null;
    }

    switch (directionToSearch) {
      case TraversalDirection.left:
      case TraversalDirection.right:
        return _findHorizontal(allNodes, from);
      case TraversalDirection.up:
      case TraversalDirection.down:
        return _findVertical(allNodes, from);
    }
  }

  FocusNode? _findHorizontal(List<CandidateNode> allNodes, CandidateNode from) {
    final bool goingLeft = directionToSearch == TraversalDirection.left;
    final int fromX = from.centerX;

    // 1. Prefer candidates on the same visual row.
    final List<CandidateNode> sameRow = allNodes.where((c) {
      final bool inDir = goingLeft ? c.centerX < fromX : c.centerX > fromX;
      return inDir && c.isOnSameRow(from, tolerance: _sameRowTolerance);
    }).toList();

    if (sameRow.isNotEmpty) {
      sameRow.sort((a, b) {
        final int dxCmp = (a.centerX - fromX).abs().compareTo((b.centerX - fromX).abs());
        if (dxCmp != 0) {
          return dxCmp;
        }
        return (a.centerY - from.centerY).abs().compareTo((b.centerY - from.centerY).abs());
      });
      return sameRow.first.node;
    }

    // 2. Fallback for asymmetric layouts (e.g. Page 1 right-column cards <-> HeroDetails):
    // allow crossing into the opposite horizontal region within a gentle horizontal cone,
    // staying inside the visible viewport so off-screen Page 2 items are never targeted.
    final List<CandidateNode> crossRow = allNodes.where((c) {
      if (scopeRect != null && !scopeRect!.overlaps(c.rect)) {
        return false;
      }
      final bool strictlyInDir = goingLeft
          ? c.rect.right <= from.rect.left - 4
          : c.rect.left >= from.rect.right + 4;
      if (!strictlyInDir) {
        return false;
      }
      final double dx = (c.centerX - fromX).abs().toDouble();
      final double dy = (c.centerY - from.centerY).abs().toDouble();
      return dx > 0 && dy <= dx * _horizontalConeMaxSlope;
    }).toList();

    if (crossRow.isEmpty) {
      return null;
    }

    crossRow.sort((a, b) {
      final double scoreA = (a.centerY - from.centerY).abs() * 4.0 + (a.centerX - fromX).abs() * 0.2;
      final double scoreB = (b.centerY - from.centerY).abs() * 4.0 + (b.centerX - fromX).abs() * 0.2;
      return scoreA.compareTo(scoreB);
    });
    return crossRow.first.node;
  }

  FocusNode? _findVertical(List<CandidateNode> allNodes, CandidateNode from) {
    final bool goingUp = directionToSearch == TraversalDirection.up;
    final int fromY = from.centerY;

    final List<CandidateNode> inDir = allNodes.where((c) {
      final int dy = goingUp ? fromY - c.centerY : c.centerY - fromY;
      return dy > 0 && !c.isOnSameRow(from, tolerance: 12.0);
    }).toList();

    if (inDir.isEmpty) {
      return null;
    }

    // Prefer candidates in the same vertical column/side of the screen so vertical
    // movement on Page 1 stays cleanly inside the right column (Settings <-> Now Playing
    // <-> Camera <-> Dock) or left column (Hero <-> Dock), while still allowing nearby
    // rows on Page 2 (whose items lie within _sameColumnTolerance) without skipping rows.
    final List<CandidateNode> sameColumn = inDir.where((c) {
      final bool overlapsX = c.rect.left < from.rect.right && c.rect.right > from.rect.left;
      final bool nearX = (c.centerX - from.centerX).abs() <= _sameColumnTolerance;
      return overlapsX || nearX;
    }).toList();

    final List<CandidateNode> pool = sameColumn.isNotEmpty ? sameColumn : inDir;

    // Pick the nearest row vertically, then closest horizontally within that row.
    pool.sort((a, b) {
      final int dyA = (a.centerY - fromY).abs();
      final int dyB = (b.centerY - fromY).abs();
      if ((dyA - dyB).abs() > _sameRowTolerance) {
        return dyA.compareTo(dyB);
      }
      final double distA = a.distanceTo(from);
      final double distB = b.distanceTo(from);
      return distA.compareTo(distB);
    });
    return pool.first.node;
  }
}

/// Snapshot of a valid focusable node with its precomputed finite bounding rect.
class CandidateNode {
  final FocusNode node;
  final Rect rect;
  final int centerX;
  final int centerY;

  CandidateNode(this.node, this.rect)
      : centerX = rect.center.dx.round(),
        centerY = rect.center.dy.round();

  static CandidateNode? tryCreate(FocusNode node) {
    final Rect? rect = safeNodeRect(node);
    if (rect == null) {
      return null;
    }
    return CandidateNode(node, rect);
  }

  bool isOnSameRow(CandidateNode other, {double tolerance = 20.0}) {
    if ((centerY - other.centerY).abs() <= tolerance) {
      return true;
    }
    return rect.top < other.rect.bottom && rect.bottom > other.rect.top;
  }

  double distanceTo(CandidateNode other) =>
      sqrt(pow(centerX - other.centerX, 2) + pow(centerY - other.centerY, 2));
}
