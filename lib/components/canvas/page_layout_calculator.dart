import 'dart:math';

import 'package:flutter/painting.dart';

/// Pure Dart layout engine shared by [CanvasGestureDetector], [EditorPageManager],
/// and bookmark/outline jump navigation.
///
/// Supports both vertical and horizontal continuous free scrolling without
/// forcing page snapping.
abstract final class PageLayoutCalculator {
  /// Returns the rendered size of a page with logical [pageSize] inside a
  /// viewport of [viewportSize] along [axis].
  static Size fittedPageSize({
    required Size pageSize,
    required Size viewportSize,
    required Axis axis,
  }) {
    if (pageSize.width <= 0 || pageSize.height <= 0) return Size.zero;

    if (axis == Axis.vertical) {
      final maxWidth = viewportSize.width > 0
          ? viewportSize.width
          : pageSize.width;
      final width = min(pageSize.width, maxWidth);
      return Size(width, pageSize.height * (width / pageSize.width));
    } else {
      final maxHeight = viewportSize.height > 0
          ? viewportSize.height
          : pageSize.height;
      final height = min(pageSize.height, maxHeight);
      return Size(pageSize.width * (height / pageSize.height), height);
    }
  }

  /// Returns the leading-edge offset (top for vertical, left for horizontal)
  /// of [pageIndex] in unscaled canvas coordinates.
  ///
  /// Matches Saber's legacy `getTopOfPage` math for vertical axis when
  /// [leadingPadding] is 0 and [pageGap] is 16.
  static double getOffsetOfPage({
    required int pageIndex,
    required List<Size> pageSizes,
    required Size viewportSize,
    required Axis axis,
    double pageGap = 16.0,
    double leadingPadding = 0.0,
  }) {
    if (pageIndex <= 0) return leadingPadding;

    double offset = leadingPadding;
    final limit = min(pageIndex, pageSizes.length);
    for (int i = 0; i < limit; i++) {
      final fitted = fittedPageSize(
        pageSize: pageSizes[i],
        viewportSize: viewportSize,
        axis: axis,
      );
      offset += pageGap;
      offset += axis == Axis.vertical ? fitted.height : fitted.width;
    }
    return offset;
  }

  /// Returns the total extent of all pages along [axis] including gaps and
  /// leading/trailing padding.
  static double getTotalExtent({
    required List<Size> pageSizes,
    required Size viewportSize,
    required Axis axis,
    double pageGap = 16.0,
    double leadingPadding = 32.0,
    double trailingPadding = 16.0,
  }) {
    if (pageSizes.isEmpty) return leadingPadding + trailingPadding;
    double extent = leadingPadding;
    for (int i = 0; i < pageSizes.length; i++) {
      final fitted = fittedPageSize(
        pageSize: pageSizes[i],
        viewportSize: viewportSize,
        axis: axis,
      );
      extent += axis == Axis.vertical ? fitted.height : fitted.width;
      extent += i == pageSizes.length - 1 ? trailingPadding : pageGap;
    }
    return extent;
  }

  /// Returns the index of the page intersecting [scrollOffset] (positive
  /// distance along [axis] from origin).
  static int getPageIndexFromOffset({
    required double scrollOffset,
    required List<Size> pageSizes,
    required Size viewportSize,
    required Axis axis,
    double pageGap = 16.0,
    double leadingPadding = 0.0,
  }) {
    if (pageSizes.isEmpty) return 0;
    if (scrollOffset <= leadingPadding) return 0;

    double offset = leadingPadding;
    for (int i = 0; i < pageSizes.length; i++) {
      final fitted = fittedPageSize(
        pageSize: pageSizes[i],
        viewportSize: viewportSize,
        axis: axis,
      );
      offset += pageGap;
      offset += axis == Axis.vertical ? fitted.height : fitted.width;
      if (scrollOffset < offset) return i;
    }
    return pageSizes.length - 1;
  }

  /// Returns the scroll translation `(dx, dy)` that positions [pageIndex] near
  /// the leading edge of the viewport along [axis].
  ///
  /// When [yRatio] is provided (`0.0..1.0`), offsets further into that page
  /// (used for jumping to a PDF bookmark destination).
  static Offset translationForPage({
    required int pageIndex,
    required List<Size> pageSizes,
    required Size viewportSize,
    required Axis axis,
    double pageGap = 16.0,
    double edgeMargin = 50.0,
    double? yRatio,
  }) {
    if (pageSizes.isEmpty) return Offset.zero;
    final clampedIdx = pageIndex.clamp(0, pageSizes.length - 1);
    final leading = getOffsetOfPage(
      pageIndex: clampedIdx,
      pageSizes: pageSizes,
      viewportSize: viewportSize,
      axis: axis,
      pageGap: pageGap,
    );

    double extraOffset = 0;
    if (yRatio != null && axis == Axis.vertical) {
      final fitted = fittedPageSize(
        pageSize: pageSizes[clampedIdx],
        viewportSize: viewportSize,
        axis: axis,
      );
      extraOffset = fitted.height * yRatio.clamp(0.0, 1.0);
    }

    if (axis == Axis.vertical) {
      return Offset(0, -(leading + extraOffset) + edgeMargin);
    } else {
      // Center horizontally if narrower than viewport, else align with margin
      final fitted = fittedPageSize(
        pageSize: pageSizes[clampedIdx],
        viewportSize: viewportSize,
        axis: axis,
      );
      final centeringBonus = viewportSize.width > fitted.width
          ? (viewportSize.width - fitted.width) / 2
          : edgeMargin;
      return Offset(-leading + centeringBonus, 0);
    }
  }

  /// If [currentOffset] is within [snapThreshold] of a page leading edge,
  /// returns that page's target leading offset; otherwise returns null so the
  /// canvas stays freely parked between pages.
  static double? computeSoftSnapOffset({
    required double currentOffset,
    required List<Size> pageSizes,
    required Size viewportSize,
    required Axis axis,
    double pageGap = 16.0,
    double snapThreshold = 42.0,
  }) {
    double? nearest;
    double bestDistance = double.infinity;

    for (int i = 0; i < pageSizes.length; i++) {
      final target = getOffsetOfPage(
        pageIndex: i,
        pageSizes: pageSizes,
        viewportSize: viewportSize,
        axis: axis,
        pageGap: pageGap,
      );
      final dist = (currentOffset - target).abs();
      if (dist < bestDistance) {
        bestDistance = dist;
        nearest = target;
      }
    }

    if (nearest != null && bestDistance <= snapThreshold && bestDistance > 1) {
      return nearest;
    }
    return null;
  }
}
