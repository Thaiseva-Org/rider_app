import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../config/app_config.dart';

/// A picked, size-checked JPEG/PNG ready for `uploadImage`.
class PickedPhoto {
  final Uint8List bytes;
  final String name;
  const PickedPhoto(this.bytes, this.name);

  bool get isJpeg =>
      bytes.length > 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF;
  bool get isPng =>
      bytes.length > 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47;
  String get contentType => isPng ? 'image/png' : 'image/jpeg';
}

class PhotoPicker {
  PhotoPicker._();

  static final _picker = ImagePicker();

  /// Asks camera vs gallery, then picks a compressed photo
  /// (≤1600px, JPEG ~72%) that stays well under the 2 MB backend limit.
  static Future<PickedPhoto?> pick(
    BuildContext context, {
    String title = 'Add photo',
  }) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 8, bottom: 8),
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              ListTile(
                leading: const Icon(Icons.photo_camera_rounded),
                title: const Text('Take a photo'),
                onTap: () => Navigator.pop(context, ImageSource.camera),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_rounded),
                title: const Text('Choose from gallery'),
                onTap: () => Navigator.pop(context, ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );
    if (source == null) return null;
    return fromSource(source);
  }

  static Future<PickedPhoto?> fromSource(ImageSource source) async {
    final file = await _picker.pickImage(
      source: source,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 72,
      requestFullMetadata: false,
    );
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    final photo = PickedPhoto(bytes, file.name);
    if (!photo.isJpeg && !photo.isPng) {
      throw const PhotoException('Use a JPEG or PNG photo.');
    }
    if (bytes.length > AppConfig.maxPhotoBytes) {
      throw const PhotoException(
        'That photo is larger than 2 MB. Please take a new photo.',
      );
    }
    return photo;
  }
}

class PhotoException implements Exception {
  final String message;
  const PhotoException(this.message);
  @override
  String toString() => message;
}
