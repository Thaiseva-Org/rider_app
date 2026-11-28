import 'package:flutter/material.dart';

/// Full-screen pinch-to-zoom photo.
class PhotoViewerScreen extends StatelessWidget {
  final ImageProvider image;
  const PhotoViewerScreen({super.key, required this.image});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
    ),
    body: InteractiveViewer(
      minScale: 1,
      maxScale: 5,
      child: Center(
        child: Image(image: image, fit: BoxFit.contain),
      ),
    ),
  );
}
