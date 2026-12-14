import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/scan/omr_scanner.dart';
import '../../core/sheet_layout.dart';
import '../../models/exam.dart';
import '../../services/scan_service.dart';
import 'review_screen.dart';

/// Live camera view. Watches for the four corner markers and takes the photo
/// by itself once they have been steady for a moment.
class ScanScreen extends StatefulWidget {
  /// OMR sheet mode: read the photo with this exam's sheet layout.
  final Exam? exam;

  /// Any other mode (question papers): handles the photo and returns true
  /// when a result was saved. Throws [ScanException] to show a message.
  final Future<bool?> Function(BuildContext context, Uint8List jpeg)? onPhoto;

  /// What to tell the teacher while no corners are found (default: the
  /// whole answer sheet).
  final String? hint;

  /// Screen title (default: স্ক্যান).
  final String? title;

  /// Close the camera after one saved sheet (a student's self exam), returning true.
  final bool closeAfterSave;

  const ScanScreen({super.key, this.exam, this.onPhoto, this.hint, this.title, this.closeAfterSave = false})
      : assert(exam != null || onPhoto != null);
  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> with WidgetsBindingObserver {
  CameraController? _cam;
  String? _error;
  bool _detecting = false;
  bool _capturing = false;
  bool _closing = false;
  bool _autoCapture = true;
  List<Pt>? _markers;
  Size? _frameSize;
  int _stableFrames = 0;
  int _scanned = 0;

  static const _framesNeeded = 2;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cam?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.inactive || s == AppLifecycleState.paused) {
      // Let the camera go while the app is away (a screenshot, the
      // notification shade, another app)...
      final cam = _cam;
      if (cam == null) return;
      _cam = null;
      if (mounted) setState(() {});
      cam.dispose();
    } else if (s == AppLifecycleState.resumed) {
      // ...and take it back on return. (This used to return early once the
      // camera was gone, so it never came back: an endless spinner.)
      if (_cam == null) _start();
    }
  }

  bool _starting = false;

  Future<void> _start() async {
    if (_starting) return;
    _starting = true;
    try {
      final cams = await availableCameras();
      final back = cams.firstWhere((c) => c.lensDirection == CameraLensDirection.back,
          orElse: () => cams.first);
      final cam = CameraController(
        back,
        ResolutionPreset.max,
        enableAudio: false,
        imageFormatGroup: Platform.isIOS ? ImageFormatGroup.bgra8888 : ImageFormatGroup.yuv420,
      );
      await cam.initialize();
      await cam.setFlashMode(FlashMode.off);
      await cam.setFocusMode(FocusMode.auto);
      if (!mounted) {
        await cam.dispose();
        return;
      }
      setState(() {
        _cam = cam;
        _error = null;
      });
      await _startStream();
    } on CameraException catch (e) {
      if (mounted) setState(() => _error = 'ক্যামেরা চালু করা যায়নি (${e.code})। ক্যামেরার অনুমতি দিন।');
    } finally {
      _starting = false;
    }
  }

  Future<void> _startStream() async {
    final cam = _cam;
    if (cam == null || cam.value.isStreamingImages) return;
    _stableFrames = 0;
    try {
      await cam.startImageStream(_onFrame);
    } on CameraException {
      // let go meanwhile (app sent to the background); resume starts it again
    }
  }

  void _onFrame(CameraImage frame) {
    if (_detecting || _capturing) return;
    final gray = frameToGray(frame);
    if (gray == null) return;
    _detecting = true;
    // Copy: the camera reuses its frame buffers.
    final copy = GrayImage(gray.width, gray.height, Uint8List.fromList(gray.data));
    detectInFrame(copy).then((pts) {
      _detecting = false;
      if (!mounted || _capturing) return;
      final prev = _markers;
      final steady = pts != null &&
          prev != null &&
          List.generate(4, (i) => _dist(pts[i], prev[i])).reduce(math.max) <
              copy.width * 0.05;
      setState(() {
        _markers = pts;
        _frameSize = Size(copy.width.toDouble(), copy.height.toDouble());
        _stableFrames = pts == null ? 0 : (steady ? _stableFrames + 1 : 1);
      });
      if (_autoCapture && _stableFrames >= _framesNeeded) _capture();
    }, onError: (Object _) {
      _detecting = false;
    });
  }

  static double _dist(Pt a, Pt b) => math.sqrt(math.pow(a.x - b.x, 2) + math.pow(a.y - b.y, 2));

  Future<void> _capture() async {
    final cam = _cam;
    if (cam == null || _capturing) return;
    setState(() => _capturing = true);
    try {
      if (cam.value.isStreamingImages) await cam.stopImageStream();
      final shot = await cam.takePicture();
      final bytes = await shot.readAsBytes();
      final bool? saved;
      if (widget.onPhoto != null) {
        if (!mounted) return;
        saved = await widget.onPhoto!(context, bytes);
      } else {
        final exam = widget.exam!;
        final reading = await scanPhoto(bytes, exam.config);
        if (!mounted) return;
        saved = await Navigator.push<bool>(
          context,
          MaterialPageRoute(builder: (_) => ReviewScreen(exam: exam, reading: reading)),
        );
      }
      if (saved == true) _scanned++;
      if (saved == true && widget.closeAfterSave && mounted) {
        _closing = true;
        Navigator.pop(context, true);
        return;
      }
    } on ScanException catch (e) {
      _toast(e.message);
    } on CameraException catch (e) {
      _toast('ছবি তোলা যায়নি (${e.code})');
    } finally {
      if (mounted && !_closing) {
        setState(() {
          _capturing = false;
          _markers = null;
          _stableFrames = 0;
        });
        // The camera may have been let go while the review screen was open.
        final cam = _cam;
        if (cam == null || !cam.value.isInitialized) {
          await _start();
        } else {
          await _startStream();
        }
      }
    }
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  @override
  Widget build(BuildContext context) {
    final cam = _cam;
    final found = _markers != null;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text('${widget.title ?? 'স্ক্যান'}${_scanned > 0 ? ' ($_scanned)' : ''}'),
        actions: [
          IconButton(
            tooltip: 'অটো ছবি',
            onPressed: () => setState(() => _autoCapture = !_autoCapture),
            icon: Icon(_autoCapture ? Icons.motion_photos_auto : Icons.motion_photos_off_outlined),
          ),
        ],
      ),
      body: _error != null
          ? Center(
              child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(_error!, style: const TextStyle(color: Colors.white)),
            ))
          : cam == null || !cam.value.isInitialized
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: [
                    Expanded(
                      child: Center(
                        child: CameraPreview(
                          cam,
                          child: CustomPaint(
                            painter: _MarkerOverlay(
                              markers: _markers,
                              frameSize: _frameSize,
                              rotation: cam.description.sensorOrientation,
                              locked: _stableFrames >= _framesNeeded || _capturing,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Container(
                      color: Colors.black,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                      child: Column(
                        children: [
                          Text(
                            _capturing
                                ? 'খাতা পড়া হচ্ছে...'
                                : found
                                    ? 'ঠিক আছে, ফোন স্থির রাখুন'
                                    : widget.hint ?? 'পুরো খাতা ফ্রেমে আনুন, চার কোণার কালো চিহ্ন যেন দেখা যায়',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white),
                          ),
                          const SizedBox(height: 12),
                          _capturing
                              ? const CircularProgressIndicator()
                              : FloatingActionButton.large(
                                  onPressed: _capture,
                                  child: const Icon(Icons.camera_alt),
                                ),
                        ],
                      ),
                    ),
                  ],
                ),
    );
  }
}

/// Draws the detected markers over the preview. Camera frames arrive in
/// sensor orientation, so points are rotated into the portrait preview.
class _MarkerOverlay extends CustomPainter {
  final List<Pt>? markers;
  final Size? frameSize;
  final int rotation;
  final bool locked;

  _MarkerOverlay({this.markers, this.frameSize, required this.rotation, required this.locked});

  Offset _map(Pt p, Size size) {
    final f = frameSize!;
    double x = p.x, y = p.y, w = f.width, h = f.height;
    switch (rotation % 360) {
      case 90:
        (x, y, w, h) = (h - p.y, p.x, h, w);
      case 180:
        (x, y) = (w - p.x, h - p.y);
      case 270:
        (x, y, w, h) = (p.y, w - p.x, h, w);
    }
    return Offset(x / w * size.width, y / h * size.height);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final m = markers;
    if (m == null || frameSize == null) return;
    final color = locked ? Colors.greenAccent : Colors.amberAccent;
    final pts = m.map((p) => _map(p, size)).toList();
    final line = Paint()
      ..color = color.withValues(alpha: 0.8)
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke;
    canvas.drawPath(Path()..addPolygon(pts, true), line);
    final dot = Paint()..color = color;
    for (final p in pts) {
      canvas.drawCircle(p, 9, dot);
    }
  }

  @override
  bool shouldRepaint(_MarkerOverlay old) =>
      old.markers != markers || old.locked != locked || old.frameSize != frameSize;
}
