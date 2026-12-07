import 'package:flutter/material.dart';
import '../../core/utils/secure_media_image.dart';

Future<void> showPhotoPreview(
  BuildContext context,
  List<ImageProvider> images, {
  int initialIndex = 0,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _PhotoPreviewPage(
        images: images
            .map(
              (image) =>
                  image is SecureMediaImage ? image.originalImage : image,
            )
            .toList(),
        initialIndex: initialIndex,
      ),
    ),
  );
}

class PhotoPreview extends StatelessWidget {
  const PhotoPreview({
    super.key,
    required this.image,
    this.width,
    this.height,
    this.fit,
    this.errorBuilder,
    this.loadingBuilder,
    this.gallery,
    this.initialIndex = 0,
  });
  final ImageProvider image;
  final double? width, height;
  final BoxFit? fit;
  final ImageErrorWidgetBuilder? errorBuilder;
  final ImageLoadingBuilder? loadingBuilder;
  final List<ImageProvider>? gallery;
  final int initialIndex;
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => showPhotoPreview(
      context,
      gallery ?? [image],
      initialIndex: initialIndex,
    ),
    child: Semantics(
      button: true,
      label: '全螢幕預覽圖片',
      child: Image(
        image: image,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: errorBuilder,
        loadingBuilder: loadingBuilder,
      ),
    ),
  );
}

class _PhotoPreviewPage extends StatefulWidget {
  const _PhotoPreviewPage({required this.images, required this.initialIndex});
  final List<ImageProvider> images;
  final int initialIndex;
  @override
  State<_PhotoPreviewPage> createState() => _PhotoPreviewPageState();
}

class _PhotoPreviewPageState extends State<_PhotoPreviewPage> {
  late final PageController _pages = PageController(
    initialPage: widget.initialIndex,
  );
  late int _index = widget.initialIndex;
  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      leading: IconButton(
        tooltip: '關閉圖片',
        icon: const Icon(Icons.close),
        onPressed: () => Navigator.pop(context),
      ),
      title: Text('${_index + 1} / ${widget.images.length}'),
    ),
    body: SafeArea(
      child: PageView.builder(
        controller: _pages,
        itemCount: widget.images.length,
        onPageChanged: (value) => setState(() => _index = value),
        itemBuilder: (_, index) => InteractiveViewer(
          minScale: 1,
          maxScale: 5,
          child: Center(
            child: Image(
              image: widget.images[index],
              fit: BoxFit.contain,
              errorBuilder: (_, error, stack) =>
                  const Text('圖片已無法顯示', style: TextStyle(color: Colors.white)),
            ),
          ),
        ),
      ),
    ),
  );
}
