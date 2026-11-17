import 'dart:io';
import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

class LiveCodeCamera extends StatefulWidget {
  const LiveCodeCamera({
    super.key,
    required this.onCandidates,
    required this.onError,
  });
  final void Function(List<String>) onCandidates;
  final ValueChanged<String> onError;

  @override
  State<LiveCodeCamera> createState() => _LiveCodeCameraState();
}

class _LiveCodeCameraState extends State<LiveCodeCamera>
    with WidgetsBindingObserver {
  CameraController? _camera;
  final BarcodeScanner _barcodeScanner = BarcodeScanner();
  final TextRecognizer _textRecognizer =
      TextRecognizer(script: TextRecognitionScript.latin);
  bool _processing = false;
  bool _closed = false;
  DateTime _lastFrame = DateTime.fromMillisecondsSinceEpoch(0);
  String? _lastDelivered;
  DateTime _lastDelivery = DateTime.fromMillisecondsSinceEpoch(0);
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  Future<void> _start() async {
    try {
      final cameras = await availableCameras();
      if (_closed) return;
      if (cameras.isEmpty) {
        widget.onError('No se encontró una cámara.');
        return;
      }
      final selected = cameras.firstWhere(
        (camera) => camera.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        selected,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup:
            Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
      );
      await controller.initialize();
      if (_closed) {
        await controller.dispose();
        return;
      }
      _camera = controller;
      if (mounted) setState(() => _error = null);
      await controller.startImageStream(_processFrame);
      if (mounted) setState(() {});
    } catch (e) {
      if (!_closed) {
        widget.onError('No se pudo iniciar la cámara: $e');
        if (mounted) setState(() => _error = 'No se pudo abrir la cámara');
      }
    }
  }

  Uint8List? _bytes(CameraImage frame) {
    if (frame.planes.length == 1) return frame.planes.first.bytes;
    if (Platform.isAndroid && frame.planes.length == 3) {
      final width = frame.width;
      final height = frame.height;
      final result = Uint8List(width * height * 3 ~/ 2);
      final y = frame.planes[0];
      final u = frame.planes[1];
      final v = frame.planes[2];
      var index = 0;
      for (var row = 0; row < height; row++) {
        final offset = row * y.bytesPerRow;
        for (var col = 0; col < width; col++) {
          result[index++] = y.bytes[offset + col * (y.bytesPerPixel ?? 1)];
        }
      }
      for (var row = 0; row < height ~/ 2; row++) {
        for (var col = 0; col < width ~/ 2; col++) {
          result[index++] = v.bytes[row * v.bytesPerRow +
              col * (v.bytesPerPixel ?? 1)];
          result[index++] = u.bytes[row * u.bytesPerRow +
              col * (u.bytesPerPixel ?? 1)];
        }
      }
      return result;
    }
    return null;
  }

  InputImage? _toInputImage(CameraImage frame) {
    final camera = _camera;
    if (camera == null) return null;
    final bytes = _bytes(frame);
    if (bytes == null) return null;
    final rotation =
        InputImageRotationValue.fromRawValue(camera.description.sensorOrientation);
    if (rotation == null) return null;
    return InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: Size(frame.width.toDouble(), frame.height.toDouble()),
        rotation: rotation,
        format: Platform.isAndroid
            ? InputImageFormat.nv21
            : InputImageFormat.bgra8888,
        bytesPerRow: Platform.isAndroid
            ? frame.width
            : frame.planes.first.bytesPerRow,
      ),
    );
  }

  Future<void> _processFrame(CameraImage frame) async {
    if (_processing || _closed || !mounted) return;
    final now = DateTime.now();
    if (now.difference(_lastFrame) < const Duration(milliseconds: 450)) return;
    _lastFrame = now;
    _processing = true;
    try {
      final image = _toInputImage(frame);
      if (image == null) return;
      final candidates = <String>[];
      final barcodes = await _barcodeScanner.processImage(image);
      for (final barcode in barcodes) {
        final code = barcode.rawValue?.trim();
        if (code != null && code.isNotEmpty) candidates.add(code);
      }
      final recognized = await _textRecognizer.processImage(image);
      for (final block in recognized.blocks) {
        for (final line in block.lines) {
          final normalized = line.text.replaceAll(RegExp(r'[\s\-]'), '');
          if (RegExp(r'^\d{3,}$').hasMatch(normalized)) {
            candidates.add(normalized);
          }
          if (RegExp(r'^[A-Za-z0-9]{3,}$').hasMatch(normalized)) {
            candidates.add(normalized);
          }
        }
      }
      if (candidates.isEmpty || _closed || !mounted) return;
      final distinct = candidates.toSet().toList();
      final key = distinct.join('|');
      if (key == _lastDelivered &&
          now.difference(_lastDelivery) < const Duration(seconds: 3)) {
        return;
      }
      _lastDelivered = key;
      _lastDelivery = now;
      widget.onCandidates(distinct);
    } catch (e) {
      debugPrint('Error al reconocer código o texto: $e');
    } finally {
      _processing = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _camera == null && !_closed) {
      _start();
    }
  }

  @override
  void dispose() {
    _closed = true;
    WidgetsBinding.instance.removeObserver(this);
    final camera = _camera;
    _camera = null;
    if (camera != null) {
      if (camera.value.isStreamingImages) {
        camera.stopImageStream().then((_) => camera.dispose())
            .catchError((Object _) {});
      } else {
        camera.dispose();
      }
    }
    _barcodeScanner.close();
    _textRecognizer.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Center(child: Text(_error!));
    final camera = _camera;
    if (camera == null || !camera.value.isInitialized) {
      return const Center(child: CircularProgressIndicator());
    }
    return SizedBox.expand(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: camera.value.previewSize!.height,
          height: camera.value.previewSize!.width,
          child: CameraPreview(camera),
        ),
      ),
    );
  }
}
