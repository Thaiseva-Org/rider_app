import 'package:flutter/widgets.dart';

/// Image provider for a URL returned by the backend's `imageUrl`.
///
/// The server normally answers with a short-lived signed https URL, but when
/// signing is unavailable it falls back to an inline `data:<type>;base64,…`
/// URL, which [NetworkImage] cannot load. Those are decoded to a
/// [MemoryImage] instead (cached, so rebuilds don't re-decode or flicker).
ImageProvider remoteImageProvider(String url) {
  if (!url.startsWith('data:')) return NetworkImage(url);
  final MemoryImage image;
  try {
    image =
        _dataImages.remove(url) ??
        MemoryImage(UriData.parse(url).contentAsBytes());
  } on FormatException {
    return NetworkImage(url); // fails into the caller's errorBuilder
  }
  _dataImages[url] = image; // most recently used last
  if (_dataImages.length > _maxCached) {
    _dataImages.remove(_dataImages.keys.first);
  }
  return image;
}

const _maxCached = 24;
// Map literals keep insertion order, so the first key is least recently used.
final _dataImages = <String, MemoryImage>{};
