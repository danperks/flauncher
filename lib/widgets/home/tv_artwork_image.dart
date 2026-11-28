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

import 'dart:ui' as ui;

import 'package:flauncher/flauncher_channel.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Loads TvProvider artwork, which may be an http(s) URL or a content:// / android.resource:// URI
/// that only the platform side can open.
class TvArtworkImage extends ImageProvider<TvArtworkImage> {
  static final FLauncherChannel _channel = FLauncherChannel();

  final String uri;

  const TvArtworkImage(this.uri);

  static ImageProvider forUri(String uri, {int maxWidth = 1920}) {
    final ImageProvider provider = uri.startsWith("http://") || uri.startsWith("https://")
        ? NetworkImage(uri)
        : TvArtworkImage(uri);
    return ResizeImage(provider, width: maxWidth, policy: ResizeImagePolicy.fit, allowUpscaling: false);
  }

  @override
  Future<TvArtworkImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(TvArtworkImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1.0, debugLabel: uri);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final Uint8List bytes = await _channel.getUriBytes(uri);
    if (bytes.isEmpty) {
      throw StateError("Unable to load $uri");
    }
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) => other is TvArtworkImage && other.uri == uri;

  @override
  int get hashCode => uri.hashCode;
}
