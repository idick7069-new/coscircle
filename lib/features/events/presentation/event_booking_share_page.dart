import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart';
import 'package:image_picker/image_picker.dart' show ImagePicker, ImageSource;
import 'package:share_plus/share_plus.dart';

import '../../../core/models/event.dart';
import '../../../core/models/participant.dart';
import '../../../core/providers/theme_mode_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/event_day_display.dart';
import '../../../core/utils/error_message.dart';
import '../../../core/utils/participant_role_style.dart';
import '../../../core/utils/picked_image_provider.dart';
import '../../../shared/widgets/cos_ui.dart';
import '../../../shared/widgets/pixel_icon.dart';

class EventBookingSharePage extends StatefulWidget {
  const EventBookingSharePage({
    super.key,
    required this.event,
    required this.bookings,
    this.imagePicker,
  });

  final CosEvent event;
  final List<EventParticipant> bookings;
  final ImagePicker? imagePicker;

  @override
  State<EventBookingSharePage> createState() => _EventBookingSharePageState();
}

class _EventBookingSharePageState extends State<EventBookingSharePage> {
  static final _cardThemes = <CosCircleThemeMode, ThemeData>{
    CosCircleThemeMode.neonDark: AppTheme.dark,
    CosCircleThemeMode.morandiLight: AppTheme.morandi,
    CosCircleThemeMode.whitePixel: AppTheme.whitePixel,
  };

  CosCircleThemeMode? _chosenTheme;
  final _scrollController = ScrollController();
  final _boundaryKey = GlobalKey();
  final _previewKey = GlobalKey();
  Color? _customBackgroundColor;
  Uint8List? _backgroundImageBytes;
  bool _pickingBackground = false;
  late final Map<int, TextEditingController> _labelControllers;
  late final Map<int, _EditableTransform> _photoTransforms;
  late final Map<int, _EditableTransform> _labelTransforms;
  late final Map<int, double> _labelFontSizes;
  late final Map<int, Color> _labelBackgroundColorByDay;
  late final Map<int, double> _labelBorderRadiusByDay;
  late final TextEditingController _messageController;
  final Map<int, Uint8List> _photoBytes = {};
  _EditableTransform _messageTransform = const _EditableTransform(
    offset: Offset(66, 760),
  );
  Color? _customMessageBackgroundColor;
  int? _pickingPhoto;
  _SelectedShareLayer? _selectedLayer;
  _EditableTransform _gestureStartTransform = const _EditableTransform();
  Offset _gestureStartFocalPoint = Offset.zero;
  int _previewPointerCount = 0;
  bool _previewScrollLocked = false;
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    _photoTransforms = {
      for (var index = 1; index <= _dayCount; index += 1)
        index: const _EditableTransform(),
    };
    _labelControllers = {
      for (var index = 1; index <= _dayCount; index += 1)
        index: TextEditingController(
          text: _bookingForDay(index)?.characterName ?? '',
        ),
    };
    _labelTransforms = {
      for (var index = 1; index <= _dayCount; index += 1)
        index: const _EditableTransform(offset: Offset(22, 260)),
    };
    _labelFontSizes = {
      for (var index = 1; index <= _dayCount; index += 1) index: 80,
    };
    _labelBackgroundColorByDay = {};
    _labelBorderRadiusByDay = {
      for (var index = 1; index <= _dayCount; index += 1) index: 36,
    };
    _messageController = TextEditingController(text: _primaryBooking.message);
  }

  @override
  void dispose() {
    for (final controller in _labelControllers.values) {
      controller.dispose();
    }
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  int get _dayCount {
    return max(
      1,
      widget.event.endDate.difference(widget.event.startDate).inDays + 1,
    );
  }

  EventParticipant? _bookingForDay(int dayIndex) {
    return widget.bookings
        .where((item) => item.dayIndex == dayIndex)
        .firstOrNull;
  }

  EventParticipant get _primaryBooking => widget.bookings.first;

  @override
  Widget build(BuildContext context) {
    final appScheme = Theme.of(context).colorScheme;
    final mode =
        _chosenTheme ??
        _cardThemes.entries
            .where((entry) => entry.value.colorScheme == appScheme)
            .firstOrNull
            ?.key ??
        CosCircleThemeMode.neonDark;
    final cardTheme = _cardThemes[mode]!;
    final scheme = cardTheme.colorScheme;
    final backgroundColor = _customBackgroundColor ?? scheme.surface;
    final messageBackgroundColor =
        _customMessageBackgroundColor ?? scheme.surfaceContainer;
    final backgroundColors = {
      scheme.surface,
      scheme.surfaceContainerLowest,
      scheme.surfaceContainerHighest,
      scheme.primaryContainer,
      scheme.secondaryContainer,
      scheme.tertiaryContainer,
    }.toList();
    final labelBackgroundColors = {
      scheme.surface,
      scheme.primary,
      scheme.secondary,
      scheme.onSurface,
      scheme.error,
      scheme.surfaceContainer,
      scheme.secondaryContainer,
      Colors.transparent,
    }.toList();
    final selectedLayer = _selectedLayer;
    return Scaffold(
      appBar: AppBar(title: const Text('預訂分享圖')),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: _sharing || _pickingPhoto != null || _pickingBackground
                ? null
                : _shareImage,
            icon: _sharing
                ? CosLoadingPulse(
                    color: Theme.of(context).colorScheme.onPrimary,
                    size: 20,
                  )
                : const PixelIcon(Icons.ios_share),
            label: Text(_sharing ? '產生中' : '分享圖片'),
          ),
        ),
      ),
      body: SafeArea(
        child: ListView(
          controller: _scrollController,
          physics: _previewScrollLocked
              ? const NeverScrollableScrollPhysics()
              : const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            CosPageHeader(
              title: '出角分享卡',
              subtitle: '整理當天角色與留言，快速分享給同好',
              leading: const CosIconBubble(icon: Icons.ios_share_outlined),
            ),
            const SizedBox(height: 10),
            _ShareComposerHero(
              event: widget.event,
              bookingCount: widget.bookings.length,
              dayCount: _dayCount,
              selectedLayer: _selectedLayer,
            ),
            const SizedBox(height: 12),
            CosCard(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
                    child: CosSectionHeader(
                      title: '分享圖預覽',
                      subtitle: '點選照片、角色名或備註即可調整',
                      icon: Icons.dashboard_customize_outlined,
                      trailing: CosBadge(
                        label: '1800 x 1200',
                        icon: Icons.crop_landscape_outlined,
                        color: Theme.of(context).colorScheme.tertiary,
                      ),
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final option in CosCircleThemeMode.values)
                        ChoiceChip(
                          label: Text(option.label),
                          selected: mode == option,
                          onSelected: _sharing
                              ? null
                              : (_) => setState(() => _chosenTheme = option),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Listener(
                    onPointerDown: (_) => _handlePreviewPointerDown(),
                    onPointerUp: (_) => _handlePreviewPointerEnd(),
                    onPointerCancel: (_) => _handlePreviewPointerEnd(),
                    child: GestureDetector(
                      key: _previewKey,
                      behavior: HitTestBehavior.translucent,
                      onTap: () => setState(() => _selectedLayer = null),
                      onScaleStart: _handlePreviewScaleStart,
                      onScaleUpdate: _handlePreviewScaleUpdate,
                      child: AspectRatio(
                        aspectRatio: 1800 / 1200,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(CosUi.radiusMd),
                          child: FittedBox(
                            child: RepaintBoundary(
                              key: _boundaryKey,
                              child: SizedBox(
                                width: 1800,
                                height: 1200,
                                child: Theme(
                                  data: cardTheme,
                                  child: _ShareCanvas(
                                    event: widget.event,
                                    bookings: widget.bookings,
                                    backgroundColor: backgroundColor,
                                    backgroundImageBytes: _backgroundImageBytes,
                                    dayCount: _dayCount,
                                    photoTransforms: _photoTransforms,
                                    photoBytes: _photoBytes,
                                    labelControllers: _labelControllers,
                                    labelTransforms: _labelTransforms,
                                    labelFontSizes: _labelFontSizes,
                                    labelBackgroundColors:
                                        _labelBackgroundColorByDay,
                                    labelBorderRadii: _labelBorderRadiusByDay,
                                    message: _messageController.text,
                                    messageTransform: _messageTransform,
                                    messageBackgroundColor:
                                        messageBackgroundColor,
                                    selectedLayer: _sharing
                                        ? null
                                        : _selectedLayer,
                                    onLayerSelected: (layer) {
                                      setState(() => _selectedLayer = layer);
                                    },
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (selectedLayer != null) ...[
                    const SizedBox(height: 8),
                    _LayerRotationControl(
                      degrees: _rotationDegrees(selectedLayer),
                      enabled: !_sharing,
                      onChanged: (degrees) =>
                          _rotateLayerTo(selectedLayer, degrees),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            _ShareGestureHint(
              selectedLayer: _selectedLayer,
              dayCount: _dayCount,
            ),
            const SizedBox(height: 12),
            _ShareQuickActionPanel(
              dayCount: _dayCount,
              selectedLayer: _selectedLayer,
              sharing: _sharing || _pickingPhoto != null || _pickingBackground,
              onShare: _shareImage,
            ),
            const SizedBox(height: 16),
            _ShareEditorPanel(
              title: '底圖與背景色',
              subtitle: '上傳自己的底圖，或使用背景配色',
              icon: Icons.palette_outlined,
              trailing: CosBadge(
                label: _hexColor(backgroundColor),
                icon: Icons.color_lens_outlined,
                highlighted: true,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed:
                            _sharing ||
                                _pickingPhoto != null ||
                                _pickingBackground
                            ? null
                            : _pickBackground,
                        icon: const Icon(Icons.add_photo_alternate_outlined),
                        label: Text(
                          _pickingBackground
                              ? '讀取底圖中'
                              : _backgroundImageBytes == null
                              ? '上傳底圖'
                              : '更換底圖',
                        ),
                      ),
                      if (_backgroundImageBytes != null)
                        TextButton.icon(
                          onPressed: _sharing || _pickingBackground
                              ? null
                              : () => setState(
                                  () => _backgroundImageBytes = null,
                                ),
                          icon: const Icon(Icons.delete_outline),
                          label: const Text('移除底圖'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_customBackgroundColor != null)
                    TextButton(
                      onPressed: () =>
                          setState(() => _customBackgroundColor = null),
                      child: const Text('使用主題背景色'),
                    ),
                  _ColorPicker(
                    color: backgroundColor,
                    onChanged: (color) =>
                        setState(() => _customBackgroundColor = color),
                  ),
                  const SizedBox(height: 12),
                  _PresetPaletteRow(
                    colors: backgroundColors,
                    selectedColor: backgroundColor,
                    onChanged: (color) =>
                        setState(() => _customBackgroundColor = color),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _ShareEditorPanel(
              title: '備註',
              subtitle: '點選預覽圖中的備註，可拖曳、縮放與旋轉',
              icon: Icons.chat_bubble_outline,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _messageController,
                    decoration: const InputDecoration(labelText: '留言內容'),
                    minLines: 2,
                    maxLines: 4,
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 12),
                  _ControlRow(
                    label: '背景',
                    child: _PresetPaletteRow(
                      colors: labelBackgroundColors,
                      selectedColor: messageBackgroundColor,
                      onChanged: (color) =>
                          setState(() => _customMessageBackgroundColor = color),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => setState(() {
                      _messageTransform = const _EditableTransform(
                        offset: Offset(66, 760),
                      );
                      _selectedLayer = _SelectedShareLayer.message();
                    }),
                    icon: const PixelIcon(Icons.refresh),
                    label: const Text('重置備註位置'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const _ShareSectionIntro(),
            const SizedBox(height: 12),
            for (var index = 1; index <= _dayCount; index += 1) ...[
              _ShareEditorPanel(
                title: 'D$index 照片與角色名',
                subtitle: '補選照片，並調整角色名的字級、底色和圓角',
                icon: Icons.badge_outlined,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_bookingForDay(index) != null) ...[
                      OutlinedButton.icon(
                        onPressed:
                            _sharing ||
                                _pickingPhoto != null ||
                                _pickingBackground
                            ? null
                            : () => _pickPhoto(index),
                        icon: const PixelIcon(
                          Icons.add_photo_alternate_outlined,
                        ),
                        label: Text(
                          _pickingPhoto == index
                              ? '讀取照片中…'
                              : _photoBytes.containsKey(index) ||
                                    _bookingForDay(
                                      index,
                                    )!.outfitImageUrl.isNotEmpty
                              ? '更換 D$index 照片'
                              : '新增 D$index 照片',
                        ),
                      ),
                      if (_photoBytes.containsKey(index))
                        TextButton(
                          onPressed:
                              _sharing ||
                                  _pickingPhoto != null ||
                                  _pickingBackground
                              ? null
                              : () => setState(() {
                                  _photoBytes.remove(index);
                                  _photoTransforms[index] =
                                      const _EditableTransform();
                                  _selectedLayer = null;
                                }),
                          child: Text(
                            _bookingForDay(index)!.outfitImageUrl.isEmpty
                                ? '移除自選照片'
                                : '還原預定照片',
                          ),
                        ),
                      const Text('自選照片僅用於分享圖，不會修改場次預定。'),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      controller: _labelControllers[index],
                      decoration: InputDecoration(
                        labelText: '角色名文字',
                        helperText: '選取預覽中的角色名，即可調整位置與角度',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    Row(
                      children: [
                        SizedBox(
                          width: 68,
                          child: Text(
                            '字級 ${(_labelFontSizes[index] ?? 80).round()}',
                          ),
                        ),
                        Expanded(
                          child: Slider(
                            min: 50,
                            max: 300,
                            value: _labelFontSizes[index] ?? 80,
                            onChanged: (value) {
                              if (kDebugMode) {
                                debugPrint(
                                  '[BookingShare] set D$index labelFontSize=$value',
                                );
                              }
                              setState(() => _labelFontSizes[index] = value);
                            },
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () {
                            setState(() {
                              _photoTransforms[index] =
                                  const _EditableTransform();
                              _labelTransforms[index] =
                                  const _EditableTransform(
                                    offset: Offset(22, 260),
                                  );
                              _labelFontSizes[index] = 80;
                              _labelBackgroundColorByDay.remove(index);
                              _labelBorderRadiusByDay[index] = 36;
                              if (kDebugMode) {
                                debugPrint(
                                  '[BookingShare] reset D$index labelFontSize=80',
                                );
                              }
                            });
                          },
                          icon: const PixelIcon(Icons.refresh),
                          label: const Text('重置'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    _ControlRow(
                      label: '背景',
                      child: _PresetPaletteRow(
                        colors: labelBackgroundColors,
                        selectedColor:
                            _labelBackgroundColorByDay[index] ??
                            labelBackgroundColors.first,
                        swatchSize: 34,
                        onChanged: (color) {
                          if (kDebugMode) {
                            debugPrint(
                              '[BookingShare] set D$index labelBackgroundColor=${_hexColor(color)}',
                            );
                          }
                          setState(
                            () => _labelBackgroundColorByDay[index] = color,
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 4),
                    _ControlRow(
                      label:
                          '圓角 ${(_labelBorderRadiusByDay[index] ?? 36).round()}',
                      child: Slider(
                        min: 0,
                        max: 100,
                        value: _labelBorderRadiusByDay[index] ?? 36,
                        onChanged: (value) {
                          if (kDebugMode) {
                            debugPrint(
                              '[BookingShare] set D$index labelBorderRadius=$value',
                            );
                          }
                          setState(
                            () => _labelBorderRadiusByDay[index] = value,
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _pickBackground() async {
    if (_sharing || _pickingPhoto != null || _pickingBackground) return;
    setState(() => _pickingBackground = true);
    try {
      final file = await (widget.imagePicker ?? ImagePicker()).pickImage(
        source: ImageSource.gallery,
        maxWidth: 2400,
        maxHeight: 1800,
        imageQuality: 90,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      Object? imageError;
      await precacheImage(
        MemoryImage(bytes),
        context,
        onError: (error, _) => imageError = error,
      );
      if (imageError != null) throw imageError!;
      if (!mounted) return;
      setState(() => _backgroundImageBytes = bytes);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('讀取底圖失敗：${userFacingError(error)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _pickingBackground = false);
    }
  }

  Future<void> _pickPhoto(int dayIndex) async {
    if (_sharing ||
        _pickingPhoto != null ||
        _pickingBackground ||
        _bookingForDay(dayIndex) == null) {
      return;
    }
    setState(() => _pickingPhoto = dayIndex);
    try {
      final file = await (widget.imagePicker ?? ImagePicker()).pickImage(
        source: ImageSource.gallery,
        maxWidth: 2000,
        maxHeight: 2400,
        imageQuality: 90,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      Object? imageError;
      await precacheImage(
        MemoryImage(bytes),
        context,
        onError: (error, _) => imageError = error,
      );
      if (imageError != null) throw imageError!;
      if (!mounted) return;
      setState(() {
        _photoBytes[dayIndex] = bytes;
        _photoTransforms[dayIndex] = const _EditableTransform();
        _selectedLayer = _SelectedShareLayer.photo(dayIndex);
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('讀取照片失敗：${userFacingError(error)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _pickingPhoto = null);
    }
  }

  void _handlePreviewScaleStart(ScaleStartDetails details) {
    final layer = _selectedLayer;
    if (_sharing || layer == null) return;
    _setPreviewScrollLocked(true);
    _gestureStartTransform = _transformForLayer(layer);
    _gestureStartFocalPoint = details.focalPoint;
  }

  void _handlePreviewScaleUpdate(ScaleUpdateDetails details) {
    final layer = _selectedLayer;
    if (_sharing || layer == null) return;
    final minScale = layer.kind == _ShareLayerKind.photo ? 1.0 : 0.5;
    final maxScale = layer.kind == _ShareLayerKind.photo ? 5.0 : 4.0;
    final canvasDelta =
        (details.focalPoint - _gestureStartFocalPoint) / _previewScale;
    final next = _gestureStartTransform.copyWith(
      offset: _gestureStartTransform.offset + canvasDelta,
      scale: (_gestureStartTransform.scale * details.scale)
          .clamp(minScale, maxScale)
          .toDouble(),
      rotation: _gestureStartTransform.rotation + details.rotation,
    );
    _setLayerTransform(layer, next);
  }

  double _rotationDegrees(_SelectedShareLayer layer) {
    final degrees = (_transformForLayer(layer).rotation * 180 / pi).round();
    if (degrees >= -180 && degrees <= 180) return degrees.toDouble();
    return ((degrees + 180) % 360 - 180).toDouble();
  }

  void _rotateLayerTo(_SelectedShareLayer layer, double degrees) {
    if (_sharing || _selectedLayer != layer) return;
    _setLayerTransform(
      layer,
      _transformForLayer(layer).copyWith(rotation: degrees * pi / 180),
    );
  }

  void _setLayerTransform(_SelectedShareLayer layer, _EditableTransform value) {
    setState(() {
      switch (layer.kind) {
        case _ShareLayerKind.photo:
          _photoTransforms[layer.dayIndex] = value;
        case _ShareLayerKind.message:
          _messageTransform = value;
        case _ShareLayerKind.label:
          _labelTransforms[layer.dayIndex] = value;
      }
    });
  }

  double get _previewScale {
    final box = _previewKey.currentContext?.findRenderObject() as RenderBox?;
    final width = box?.size.width;
    if (width == null || width <= 0) return 1;
    return width / 1800;
  }

  void _handlePreviewPointerDown() {
    _previewPointerCount += 1;
    if (_selectedLayer != null || _previewPointerCount > 1) {
      _setPreviewScrollLocked(true);
    }
  }

  void _handlePreviewPointerEnd() {
    _previewPointerCount = max(0, _previewPointerCount - 1);
    if (_previewPointerCount == 0) {
      _setPreviewScrollLocked(false);
    }
  }

  void _setPreviewScrollLocked(bool locked) {
    if (_previewScrollLocked == locked) return;
    setState(() => _previewScrollLocked = locked);
  }

  _EditableTransform _transformForLayer(_SelectedShareLayer layer) {
    if (layer.kind == _ShareLayerKind.message) return _messageTransform;
    if (layer.kind == _ShareLayerKind.photo) {
      return _photoTransforms[layer.dayIndex] ?? const _EditableTransform();
    }
    return _labelTransforms[layer.dayIndex] ??
        const _EditableTransform(offset: Offset(22, 260));
  }

  Future<void> _shareImage() async {
    if (_sharing || _pickingPhoto != null || _pickingBackground) return;
    setState(() => _sharing = true);
    try {
      // ListView may dispose the preview while the lower controls are visible.
      // Remount it and bring it into the paint area before reading its pixels.
      if (_scrollController.hasClients) _scrollController.jumpTo(0);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final preview = _previewKey.currentContext;
      if (preview != null && preview.mounted) {
        await Scrollable.ensureVisible(preview, alignment: 0);
        await WidgetsBinding.instance.endOfFrame;
      }
      if (!mounted) return;
      final boundary =
          _boundaryKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) throw StateError('分享圖預覽尚未準備完成');
      final image = await boundary.toImage(pixelRatio: 2);
      final ByteData? byteData;
      try {
        byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      } finally {
        image.dispose();
      }
      final bytes = byteData?.buffer.asUint8List();
      if (bytes == null) return;
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      await SharePlus.instance.share(
        ShareParams(
          title: '${eventDisplayName(widget.event)} 參加預定',
          text: '${eventDisplayName(widget.event)} 參加預定',
          files: [XFile.fromData(bytes, mimeType: 'image/png')],
          fileNameOverrides: ['coscircle_booking_${widget.event.id}.png'],
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('分享圖片失敗：${userFacingError(error)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }
}

class _ShareComposerHero extends StatelessWidget {
  const _ShareComposerHero({
    required this.event,
    required this.bookingCount,
    required this.dayCount,
    required this.selectedLayer,
  });

  final CosEvent event;
  final int bookingCount;
  final int dayCount;
  final _SelectedShareLayer? selectedLayer;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final layerLabel = selectedLayer?.name ?? '等待選取';
    final dateText = DateFormat('MM/dd', 'zh_TW').format(event.startDate);

    return CosReveal(
      child: CosCard(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final intro = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const CosLogoMark(size: 46),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            eventDisplayName(event),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(fontWeight: FontWeight.w900),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '把出角、留言和活動日整理成一張可分享的同好名片。',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    CosBadge(
                      label: '$dateText 開始',
                      icon: Icons.calendar_month_outlined,
                      color: scheme.primary,
                      highlighted: true,
                    ),
                    CosBadge(
                      label: '$bookingCount 張名片',
                      icon: Icons.badge_outlined,
                      color: scheme.secondary,
                    ),
                    CosBadge(
                      label: '$dayCount 日',
                      icon: Icons.view_week_outlined,
                      color: scheme.tertiary,
                    ),
                    CosBadge(label: layerLabel, icon: Icons.layers_outlined),
                  ],
                ),
              ],
            );

            return intro;
          },
        ),
      ),
    );
  }
}

class _ShareGestureHint extends StatelessWidget {
  const _ShareGestureHint({
    required this.selectedLayer,
    required this.dayCount,
  });

  final _SelectedShareLayer? selectedLayer;
  final int dayCount;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selected = selectedLayer;
    final title = selected == null ? '尚未選取圖層' : '正在編輯 ${selected.name}';
    final description = selected == null
        ? '點選預覽圖中的照片、角色名或備註，再調整位置或角度'
        : dayCount > 1 && selected.kind != _ShareLayerKind.message
        ? '目前只會調整 D${selected.dayIndex} 的圖層'
        : '拖曳可移動圖層，也可用預覽下方的控制項旋轉';

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: selected == null
            ? scheme.surfaceContainerLowest
            : scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(CosUi.radiusLg),
        border: Border.all(
          color: selected == null ? scheme.outlineVariant : scheme.secondary,
          width: 2,
        ),
      ),
      child: Row(
        children: [
          CosIconBubble(
            icon: selected == null ? Icons.touch_app_outlined : Icons.open_with,
            color: selected == null ? scheme.primary : scheme.secondary,
            size: 38,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LayerRotationControl extends StatelessWidget {
  const _LayerRotationControl({
    required this.degrees,
    required this.enabled,
    required this.onChanged,
  });

  final double degrees;
  final bool enabled;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    void turnBy(double delta) {
      final angle = degrees + delta;
      onChanged(
        angle > 180
            ? angle - 360
            : angle < -180
            ? angle + 360
            : angle,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('旋轉 ${degrees.round()}°'),
        Slider(
          key: const ValueKey('share-rotation-slider'),
          min: -180,
          max: 180,
          divisions: 360,
          value: degrees,
          label: '${degrees.round()}°',
          semanticFormatterCallback: (value) => '旋轉 ${value.round()} 度',
          onChanged: enabled ? onChanged : null,
        ),
        Wrap(
          spacing: 8,
          children: [
            IconButton(
              tooltip: '向左旋轉 15°',
              onPressed: enabled ? () => turnBy(-15) : null,
              icon: const Icon(Icons.rotate_left),
            ),
            TextButton(
              onPressed: enabled ? () => onChanged(0) : null,
              child: const Text('角度歸零'),
            ),
            IconButton(
              tooltip: '向右旋轉 15°',
              onPressed: enabled ? () => turnBy(15) : null,
              icon: const Icon(Icons.rotate_right),
            ),
          ],
        ),
      ],
    );
  }
}

class _ShareQuickActionPanel extends StatelessWidget {
  const _ShareQuickActionPanel({
    required this.dayCount,
    required this.selectedLayer,
    required this.sharing,
    required this.onShare,
  });

  final int dayCount;
  final _SelectedShareLayer? selectedLayer;
  final bool sharing;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final layerText = selectedLayer?.name ?? '尚未選取';

    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(CosUi.radiusLg),
        border: Border.all(color: scheme.primary, width: 2),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final summary = Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                CosBadge(
                  label: '$dayCount 日',
                  icon: Icons.calendar_month_outlined,
                  color: scheme.primary,
                  highlighted: true,
                ),
                CosBadge(
                  label: layerText,
                  icon: Icons.layers_outlined,
                  color: scheme.secondary,
                ),
                CosBadge(
                  label: '社群貼文尺寸',
                  icon: Icons.crop_landscape_outlined,
                  color: scheme.tertiary,
                ),
              ],
            );
            final button = FilledButton.icon(
              onPressed: sharing ? null : onShare,
              icon: sharing
                  ? CosLoadingPulse(color: scheme.onPrimary, size: 20)
                  : const PixelIcon(Icons.ios_share),
              label: Text(sharing ? '產生中' : '產生並分享'),
            );
            if (constraints.maxWidth < 390) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [summary, const SizedBox(height: 12), button],
              );
            }
            return Row(
              children: [
                Expanded(child: summary),
                const SizedBox(width: 12),
                button,
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ShareEditorPanel extends StatelessWidget {
  const _ShareEditorPanel({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.child,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(CosUi.radiusLg),
        border: Border.all(color: scheme.outlineVariant, width: 2),
        boxShadow: [CosUi.softShadow(scheme.shadow)],
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CosSectionHeader(
              title: title,
              subtitle: subtitle,
              icon: icon,
              trailing: trailing,
            ),
            const SizedBox(height: 14),
            child,
          ],
        ),
      ),
    );
  }
}

class _ShareSectionIntro extends StatelessWidget {
  const _ShareSectionIntro();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Row(
      children: [
        CosIconBubble(
          icon: Icons.theater_comedy_outlined,
          color: scheme.tertiary,
          size: 38,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '角色名樣式',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 2),
              Text(
                '每一天可設定不同標籤，適合多日活動分別出角',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ControlRow extends StatelessWidget {
  const _ControlRow({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final labelWidget = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(
        context,
      ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 330) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [labelWidget, const SizedBox(height: 6), child],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(width: 76, child: labelWidget),
            const SizedBox(width: 8),
            Expanded(child: child),
          ],
        );
      },
    );
  }
}

class _PresetPaletteRow extends StatelessWidget {
  const _PresetPaletteRow({
    required this.colors,
    required this.selectedColor,
    required this.onChanged,
    this.swatchSize = 38,
  });

  final List<Color> colors;
  final Color selectedColor;
  final ValueChanged<Color> onChanged;
  final double swatchSize;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final color in colors)
          _ColorSwatchButton(
            color: color,
            selected: color == selectedColor,
            size: swatchSize,
            onTap: () => onChanged(color),
          ),
      ],
    );
  }
}

class _ShareCanvas extends StatelessWidget {
  const _ShareCanvas({
    required this.event,
    required this.bookings,
    required this.backgroundColor,
    this.backgroundImageBytes,
    required this.dayCount,
    required this.photoTransforms,
    required this.photoBytes,
    required this.labelControllers,
    required this.labelTransforms,
    required this.labelFontSizes,
    required this.labelBackgroundColors,
    required this.labelBorderRadii,
    required this.message,
    required this.messageTransform,
    required this.messageBackgroundColor,
    required this.selectedLayer,
    required this.onLayerSelected,
  });

  final CosEvent event;
  final List<EventParticipant> bookings;
  final Color backgroundColor;
  final Uint8List? backgroundImageBytes;
  final int dayCount;
  final Map<int, _EditableTransform> photoTransforms;
  final Map<int, Uint8List> photoBytes;
  final Map<int, TextEditingController> labelControllers;
  final Map<int, _EditableTransform> labelTransforms;
  final Map<int, double> labelFontSizes;
  final Map<int, Color> labelBackgroundColors;
  final Map<int, double> labelBorderRadii;
  final String message;
  final _EditableTransform messageTransform;
  final Color messageBackgroundColor;
  final _SelectedShareLayer? selectedLayer;
  final ValueChanged<_SelectedShareLayer> onLayerSelected;

  EventParticipant get primary => bookings.first;

  @override
  Widget build(BuildContext context) {
    final days = [for (var index = 1; index <= dayCount; index += 1) index];
    final scheme = Theme.of(context).colorScheme;
    final accent = scheme.primary;
    final secondary = scheme.secondary;
    return DecoratedBox(
      decoration: BoxDecoration(color: backgroundColor),
      child: Stack(
        children: [
          if (backgroundImageBytes != null)
            Positioned.fill(
              child: Image.memory(
                backgroundImageBytes!,
                key: const ValueKey('share-background-image'),
                fit: BoxFit.cover,
                excludeFromSemantics: true,
              ),
            ),
          Positioned(
            left: 42,
            right: 42,
            top: 34,
            child: _TicketHeader(event: event, accent: accent),
          ),
          Positioned(
            left: 42,
            top: 154,
            width: 470,
            bottom: 42,
            child: _InfoPanel(
              event: event,
              participant: primary,
              accent: accent,
              secondary: secondary,
            ),
          ),
          Positioned(
            left: 548,
            right: 42,
            top: 154,
            bottom: 42,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(CosUi.radiusLg),
                border: Border.all(color: scheme.outlineVariant, width: 3),
              ),
              child: Padding(
                padding: const EdgeInsets.all(26),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final dayIndex in days)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: _DayColumn(
                            event: event,
                            dayIndex: dayIndex,
                            participant: bookings
                                .where((item) => item.dayIndex == dayIndex)
                                .firstOrNull,
                            photoBytes: photoBytes[dayIndex],
                            photoTransform:
                                photoTransforms[dayIndex] ??
                                const _EditableTransform(),
                            labelController: labelControllers[dayIndex]!,
                            labelTransform:
                                labelTransforms[dayIndex] ??
                                const _EditableTransform(
                                  offset: Offset(22, 260),
                                ),
                            labelFontSize: labelFontSizes[dayIndex] ?? 80,
                            labelBackgroundColor:
                                labelBackgroundColors[dayIndex] ??
                                scheme.surface,
                            labelBorderRadius: labelBorderRadii[dayIndex] ?? 36,
                            showDayLabel: dayCount > 1,
                            selectedLayer: selectedLayer,
                            onLayerSelected: onLayerSelected,
                            accent: accent,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 532,
            top: 184,
            bottom: 72,
            child: _TicketPerforation(color: accent.withValues(alpha: 0.35)),
          ),
          if (message.trim().isNotEmpty)
            Positioned.fill(
              child: _TransformableLayer(
                key: const ValueKey('share-message-layer'),
                transform: messageTransform,
                isSelected: selectedLayer == _SelectedShareLayer.message(),
                onSelected: () =>
                    onLayerSelected(_SelectedShareLayer.message()),
                child: Container(
                  key: const ValueKey('share-message-background'),
                  constraints: const BoxConstraints(maxWidth: 422),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: messageBackgroundColor,
                    borderRadius: BorderRadius.circular(CosUi.radiusMd),
                  ),
                  child: Text(
                    message.trimRight(),
                    textWidthBasis: TextWidthBasis.longestLine,
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _readableTextColor(
                        messageBackgroundColor,
                        base: scheme.surfaceContainerLowest,
                      ),
                      fontSize: 44,
                      fontWeight: FontWeight.w900,
                      height: 1.04,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TicketHeader extends StatelessWidget {
  const _TicketHeader({required this.event, required this.accent});

  final CosEvent event;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(CosUi.radiusLg),
        border: Border.all(color: scheme.outlineVariant, width: 2),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 22),
        child: Row(
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(CosUi.radiusMd),
              ),
              child: Icon(Icons.auto_awesome, color: accent, size: 42),
            ),
            const SizedBox(width: 24),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'CosCircle Meetup Pass',
                    style: TextStyle(
                      color: scheme.secondary,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0,
                    ),
                  ),
                  Text(
                    '${eventDisplayName(event)} / COSPLAY 參加預定',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: scheme.onSurface,
                      fontSize: 44,
                      fontWeight: FontWeight.w900,
                      height: 1.04,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 18),
            _HeaderPill(label: _dateText(event), color: accent),
          ],
        ),
      ),
    );
  }
}

class _HeaderPill extends StatelessWidget {
  const _HeaderPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(CosUi.radiusMd),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: scheme.onPrimary,
            fontSize: 25,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
  }
}

class _TicketPerforation extends StatelessWidget {
  const _TicketPerforation({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (var index = 0; index < 13; index += 1)
          Container(
            width: 16,
            height: 16,
            decoration: BoxDecoration(color: color),
          ),
      ],
    );
  }
}

class _InfoPanel extends StatelessWidget {
  const _InfoPanel({
    required this.event,
    required this.participant,
    required this.accent,
    required this.secondary,
  });

  final CosEvent event;
  final EventParticipant participant;
  final Color accent;
  final Color secondary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final role = participantRoleLabel(participant.role);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(CosUi.radiusLg),
        border: Border.all(color: scheme.outlineVariant, width: 3),
        boxShadow: [
          BoxShadow(
            color: scheme.surface,
            blurRadius: 0,
            offset: const Offset(6, 6),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 76,
                  height: 76,
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(CosUi.radiusMd),
                  ),
                  child: Icon(
                    Icons.theater_comedy_outlined,
                    color: scheme.onPrimary,
                    size: 42,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    '找同好 / 約碰面 / 交換作品',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: accent,
                      fontSize: 25,
                      fontWeight: FontWeight.w900,
                      height: 1.06,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Expanded(
              flex: 2,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  eventDisplayName(event),
                  textAlign: TextAlign.start,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: scheme.onSurface,
                    fontSize: 38,
                    fontWeight: FontWeight.w900,
                    height: 1.02,
                  ),
                ),
              ),
            ),
            _MetaStrip(
              icon: Icons.event_available_outlined,
              label: _dateText(event),
              color: secondary,
            ),
            const SizedBox(height: 12),
            _MetaStrip(icon: Icons.badge_outlined, label: role, color: accent),
            const SizedBox(height: 12),
            _Box(
              label: 'CN / 名字',
              text: participant.nickname,
              maxLines: 2,
              contentFontSize: 66,
              centerContent: true,
              accent: accent,
            ),
            const SizedBox(height: 12),
            const Spacer(flex: 5),
            const SizedBox(height: 8),
            Text(
              '#${eventDisplayName(event).replaceAll(' ', '')} #cosplay #CosCircle',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: scheme.onSurface,
                fontSize: 22,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetaStrip extends StatelessWidget {
  const _MetaStrip({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(CosUi.radiusMd),
        border: Border.all(color: color.withValues(alpha: 0.26), width: 2),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        child: Row(
          children: [
            Icon(icon, color: color, size: 30),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: scheme.onSurface,
                  fontSize: 25,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({
    required this.label,
    required this.text,
    required this.maxLines,
    required this.accent,
    this.contentFontSize = 22,
    this.centerContent = false,
  });

  final String label;
  final String text;
  final int maxLines;
  final Color accent;
  final double contentFontSize;
  final bool centerContent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      flex: maxLines,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(CosUi.radiusMd),
          border: Border.all(color: accent.withValues(alpha: 0.34), width: 3),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: centerContent
              ? MainAxisAlignment.center
              : MainAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: accent,
                fontSize: 22,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (text.isNotEmpty)
              Expanded(
                child: Align(
                  alignment: centerContent
                      ? Alignment.center
                      : Alignment.topLeft,
                  child: Text(
                    text,
                    textAlign: centerContent
                        ? TextAlign.center
                        : TextAlign.start,
                    maxLines: maxLines,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: scheme.onSurface,
                      fontSize: contentFontSize,
                      fontWeight: FontWeight.w900,
                      height: 1.04,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DayColumn extends StatelessWidget {
  const _DayColumn({
    required this.event,
    required this.dayIndex,
    required this.participant,
    required this.photoBytes,
    required this.photoTransform,
    required this.labelController,
    required this.labelTransform,
    required this.labelFontSize,
    required this.labelBackgroundColor,
    required this.labelBorderRadius,
    required this.showDayLabel,
    required this.selectedLayer,
    required this.onLayerSelected,
    required this.accent,
  });

  final CosEvent event;
  final int dayIndex;
  final EventParticipant? participant;
  final Uint8List? photoBytes;
  final _EditableTransform photoTransform;
  final TextEditingController labelController;
  final _EditableTransform labelTransform;
  final double labelFontSize;
  final Color labelBackgroundColor;
  final double labelBorderRadius;
  final bool showDayLabel;
  final _SelectedShareLayer? selectedLayer;
  final ValueChanged<_SelectedShareLayer> onLayerSelected;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final date = event.startDate.add(Duration(days: dayIndex - 1));
    final photoLayer = _SelectedShareLayer.photo(dayIndex);
    final labelLayer = _SelectedShareLayer.label(dayIndex);
    if (kDebugMode) {
      debugPrint(
        '[BookingShare] canvas D$dayIndex labelFontSize=$labelFontSize',
      );
    }
    return Column(
      children: [
        if (showDayLabel) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(CosUi.radiusMd),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 10,
                ),
                child: Text(
                  'DAY $dayIndex',
                  style: TextStyle(
                    color: scheme.onPrimary,
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(CosUi.radiusLg),
                  border: Border.all(color: scheme.outlineVariant, width: 7),
                  boxShadow: [
                    BoxShadow(
                      color: scheme.surface,
                      blurRadius: 0,
                      offset: const Offset(6, 6),
                    ),
                  ],
                ),
                child: Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    if (photoBytes != null ||
                        participant?.outfitImageUrl.isNotEmpty == true)
                      Positioned.fill(
                        child: _TransformableLayer(
                          transform: photoTransform,
                          isSelected: selectedLayer == photoLayer,
                          minScale: 1,
                          maxScale: 5,
                          onSelected: () => onLayerSelected(photoLayer),
                          child: Image(
                            key: ValueKey('share-photo-$dayIndex'),
                            image: photoBytes != null
                                ? MemoryImage(photoBytes!)
                                : pickedImageProvider(
                                    participant!.outfitImageUrl,
                                    original: true,
                                  )!,
                            fit: BoxFit.cover,
                            width: constraints.maxWidth * 1.18,
                            height: constraints.maxHeight * 1.18,
                          ),
                        ),
                      )
                    else
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.all(26),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(
                                CosUi.radiusMd,
                              ),
                              border: Border.all(
                                color: accent.withValues(alpha: 0.2),
                                width: 2,
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.add_photo_alternate_outlined,
                                    color: accent,
                                    size: 46,
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    '未發布此日照片',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: scheme.secondary,
                                      fontSize: 24,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (labelController.text.trim().isNotEmpty)
                      Positioned.fill(
                        child: _TransformableLayer(
                          transform: labelTransform,
                          isSelected: selectedLayer == labelLayer,
                          minScale: 0.5,
                          maxScale: 4,
                          onSelected: () => onLayerSelected(labelLayer),
                          child: DecoratedBox(
                            key: ValueKey('share-label-background-$dayIndex'),
                            decoration: BoxDecoration(
                              color: labelBackgroundColor,
                              borderRadius: BorderRadius.circular(
                                labelBorderRadius,
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: max(1, constraints.maxWidth - 72),
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    labelController.text.trim(),
                                    textWidthBasis: TextWidthBasis.longestLine,
                                    maxLines: 1,
                                    softWrap: false,
                                    style: TextStyle(
                                      color: _readableTextColor(
                                        labelBackgroundColor,
                                        base: scheme.surfaceContainer,
                                      ),
                                      fontSize: labelFontSize,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(CosUi.radiusLg),
                            border: Border.all(color: accent, width: 5),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surface.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(CosUi.radiusMd),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            child: Text(
              DateFormat('M/d (E)', 'zh_TW').format(date),
              style: TextStyle(
                color: scheme.onSurface,
                fontSize: 32,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TransformableLayer extends StatefulWidget {
  const _TransformableLayer({
    super.key,
    required this.transform,
    required this.isSelected,
    required this.onSelected,
    required this.child,
    this.minScale = 0.5,
    this.maxScale = 4,
  });

  final _EditableTransform transform;
  final bool isSelected;
  final VoidCallback onSelected;
  final Widget child;
  final double minScale;
  final double maxScale;

  @override
  State<_TransformableLayer> createState() => _TransformableLayerState();
}

class _TransformableLayerState extends State<_TransformableLayer> {
  final _childKey = GlobalKey();
  Size _childSize = Size.zero;

  @override
  Widget build(BuildContext context) {
    _measureChildAfterLayout();
    return LayoutBuilder(
      builder: (context, constraints) {
        final bounds = Size(constraints.maxWidth, constraints.maxHeight);
        final transform = _clampTransform(widget.transform, bounds);
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned(
              left: transform.offset.dx,
              top: transform.offset.dy,
              child: GestureDetector(
                behavior: HitTestBehavior.deferToChild,
                onTap: widget.onSelected,
                child: Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..rotateZ(transform.rotation)
                    ..scaleByDouble(transform.scale, transform.scale, 1, 1),
                  child: Stack(
                    key: _childKey,
                    clipBehavior: Clip.none,
                    children: [
                      widget.child,
                      if (widget.isSelected)
                        Positioned(right: -8, top: -8, child: _MoveHandle()),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  void _measureChildAfterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final box = _childKey.currentContext?.findRenderObject() as RenderBox?;
      final nextSize = box?.size ?? Size.zero;
      if (nextSize != _childSize) {
        setState(() => _childSize = nextSize);
      }
    });
  }

  _EditableTransform _clampTransform(
    _EditableTransform transform,
    Size bounds,
  ) {
    if (_childSize == Size.zero ||
        !bounds.width.isFinite ||
        !bounds.height.isFinite) {
      return transform;
    }

    final scale = transform.scale
        .clamp(widget.minScale, widget.maxScale)
        .toDouble();
    final width = _childSize.width * scale;
    final height = _childSize.height * scale;
    final cosValue = cos(transform.rotation).abs();
    final sinValue = sin(transform.rotation).abs();
    final rotatedWidth = width * cosValue + height * sinValue;
    final rotatedHeight = width * sinValue + height * cosValue;
    final halfWidth = rotatedWidth / 2;
    final halfHeight = rotatedHeight / 2;
    final currentCenter = Offset(
      transform.offset.dx + _childSize.width / 2,
      transform.offset.dy + _childSize.height / 2,
    );
    final centerX = _clampCenter(currentCenter.dx, halfWidth, bounds.width);
    final centerY = _clampCenter(currentCenter.dy, halfHeight, bounds.height);
    return transform.copyWith(
      offset: Offset(
        centerX - _childSize.width / 2,
        centerY - _childSize.height / 2,
      ),
      scale: scale,
    );
  }

  double _clampCenter(double value, double halfExtent, double maxExtent) {
    final minValue = halfExtent;
    final maxValue = maxExtent - halfExtent;
    if (minValue > maxValue) {
      return value.clamp(maxValue, minValue).toDouble();
    }
    return value.clamp(minValue, maxValue).toDouble();
  }
}

class _MoveHandle extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(CosUi.radiusSm),
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: const [
          BoxShadow(
            color: AppTheme.midnight,
            blurRadius: 0,
            offset: Offset(2, 2),
          ),
        ],
      ),
      child: const Padding(
        padding: EdgeInsets.all(7),
        child: PixelIcon(Icons.open_with, color: Colors.white, size: 22),
      ),
    );
  }
}

class _ColorSwatchButton extends StatelessWidget {
  const _ColorSwatchButton({
    required this.color,
    required this.selected,
    required this.onTap,
    this.size = 34,
  });

  final Color color;
  final bool selected;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(CosUi.radiusMd),
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(CosUi.radiusSm),
          border: Border.all(
            color: selected
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).colorScheme.outlineVariant,
            width: selected ? 4 : 2,
          ),
          boxShadow: selected
              ? const [
                  BoxShadow(
                    color: AppTheme.midnight,
                    blurRadius: 0,
                    offset: Offset(2, 2),
                  ),
                ]
              : null,
        ),
        child: color.a == 0
            ? Center(
                child: Text(
                  '無',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 14,
                  ),
                ),
              )
            : selected
            ? PixelIcon(Icons.check, size: 18, color: _readableTextColor(color))
            : null,
      ),
    );
  }
}

class _SelectedShareLayer {
  const _SelectedShareLayer._(this.dayIndex, this.kind);

  factory _SelectedShareLayer.photo(int dayIndex) {
    return _SelectedShareLayer._(dayIndex, _ShareLayerKind.photo);
  }

  factory _SelectedShareLayer.label(int dayIndex) {
    return _SelectedShareLayer._(dayIndex, _ShareLayerKind.label);
  }

  factory _SelectedShareLayer.message() =>
      const _SelectedShareLayer._(0, _ShareLayerKind.message);

  String get name => switch (kind) {
    _ShareLayerKind.photo => 'D$dayIndex 照片',
    _ShareLayerKind.label => 'D$dayIndex 角色名',
    _ShareLayerKind.message => '備註',
  };

  final int dayIndex;
  final _ShareLayerKind kind;

  @override
  bool operator ==(Object other) {
    return other is _SelectedShareLayer &&
        other.dayIndex == dayIndex &&
        other.kind == kind;
  }

  @override
  int get hashCode => Object.hash(dayIndex, kind);
}

enum _ShareLayerKind { photo, label, message }

class _EditableTransform {
  const _EditableTransform({
    this.offset = Offset.zero,
    this.scale = 1,
    this.rotation = 0,
  });

  final Offset offset;
  final double scale;
  final double rotation;

  _EditableTransform copyWith({
    Offset? offset,
    double? scale,
    double? rotation,
  }) {
    return _EditableTransform(
      offset: offset ?? this.offset,
      scale: scale ?? this.scale,
      rotation: rotation ?? this.rotation,
    );
  }
}

class _ColorPicker extends StatelessWidget {
  const _ColorPicker({required this.color, required this.onChanged});

  final Color color;
  final ValueChanged<Color> onChanged;

  @override
  Widget build(BuildContext context) {
    final red = _channel(color, 16);
    final green = _channel(color, 8);
    final blue = _channel(color, 0);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(
          color: Theme.of(context).colorScheme.outlineVariant,
          width: 2,
        ),
        borderRadius: BorderRadius.circular(CosUi.radiusMd),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
        child: Column(
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(CosUi.radiusSm),
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                      width: 2,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            _ColorChannelSlider(
              label: 'R',
              value: red,
              color: Colors.red,
              onChanged: (value) =>
                  onChanged(Color.fromARGB(255, value.round(), green, blue)),
            ),
            _ColorChannelSlider(
              label: 'G',
              value: green,
              color: Colors.green,
              onChanged: (value) =>
                  onChanged(Color.fromARGB(255, red, value.round(), blue)),
            ),
            _ColorChannelSlider(
              label: 'B',
              value: blue,
              color: Colors.blue,
              onChanged: (value) =>
                  onChanged(Color.fromARGB(255, red, green, value.round())),
            ),
          ],
        ),
      ),
    );
  }

  int _channel(Color color, int shift) => (color.toARGB32() >> shift) & 0xff;
}

class _ColorChannelSlider extends StatelessWidget {
  const _ColorChannelSlider({
    required this.label,
    required this.value,
    required this.color,
    required this.onChanged,
  });

  final String label;
  final int value;
  final Color color;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 28,
          child: Text(label, style: TextStyle(color: color)),
        ),
        Expanded(
          child: Slider(
            min: 0,
            max: 255,
            value: value.toDouble(),
            activeColor: color,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 36,
          child: Text(
            '$value',
            textAlign: TextAlign.end,
            style: Theme.of(context).textTheme.labelMedium,
          ),
        ),
      ],
    );
  }
}

String _dateText(CosEvent event) {
  if (event.startDate == event.endDate) {
    return DateFormat('yyyy/MM/dd').format(event.startDate);
  }
  return '${DateFormat('yyyy/MM/dd').format(event.startDate)} - ${DateFormat('MM/dd').format(event.endDate)}';
}

Color _readableTextColor(Color backgroundColor, {Color? base}) {
  final background = base == null
      ? backgroundColor
      : Color.alphaBlend(backgroundColor, base);
  return background.computeLuminance() > 0.179 ? Colors.black : Colors.white;
}

String _hexColor(Color color) {
  return '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';
}
