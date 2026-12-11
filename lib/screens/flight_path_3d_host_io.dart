import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_windows/webview_windows.dart' as win;

/// Three.js flight-path scene (grid + ribbon). Windows uses WebView2.
class FlightPath3dHost extends StatefulWidget {
  const FlightPath3dHost({
    super.key,
    required this.points,
    required this.eastM,
    required this.northM,
    required this.upM,
    required this.yawDeg,
    required this.speedMs,
    this.altHoldMarks = const [],
    this.posHoldMarks = const [],
  });

  /// [east, north, up] metres from arm / home.
  final List<List<double>> points;
  final double eastM;
  final double northM;
  final double upM;
  final double yawDeg;
  final double speedMs;
  final List<List<double>> altHoldMarks;
  final List<List<double>> posHoldMarks;

  @override
  State<FlightPath3dHost> createState() => FlightPath3dHostState();
}

class FlightPath3dHostState extends State<FlightPath3dHost> {
  WebViewController? _mobileController;
  win.WebviewController? _winController;
  StreamSubscription? _winLoadSub;
  bool _ready = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  @override
  void dispose() {
    _winLoadSub?.cancel();
    final winC = _winController;
    _winController = null;
    if (winC != null) {
      unawaited(winC.dispose());
    }
    super.dispose();
  }

  static String _safeJs(String js) =>
      js.replaceAll('</script>', r'<\/script>');

  Future<String> _buildHtml() async {
    final three = _safeJs(
      await rootBundle.loadString('assets/3d/vendor/three.min.js'),
    );
    final orbit = _safeJs(
      await rootBundle.loadString('assets/3d/vendor/OrbitControls.js'),
    );
    final sceneHtml =
        await rootBundle.loadString('assets/3d/flight_path_scene.html');
    final bodyMatch = RegExp(
      r'<body[^>]*>([\s\S]*)</body>',
      caseSensitive: false,
    ).firstMatch(sceneHtml);
    final body = bodyMatch?.group(1) ?? sceneHtml;

    return '''
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8"/>
<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no"/>
<style>
html,body{margin:0;height:100%;background:#141414;overflow:hidden;touch-action:none}
canvas{display:block;width:100%;height:100%}
#err{position:absolute;left:12px;bottom:12px;color:#ff8888;font:12px monospace;display:none;max-width:90%;pointer-events:none}
</style>
<script>$three</script>
<script>$orbit</script>
</head>
<body>
$body
</body>
</html>
''';
  }

  Future<void> _boot() async {
    try {
      final html = await _buildHtml();
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/fc_flight_path_v8.html');
      await file.writeAsString(html, flush: true);

      if (!kIsWeb && Platform.isWindows) {
        await _bootWindows(file);
      } else {
        await _bootMobile(file);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '3D path load failed: $e');
    }
  }

  Future<void> _bootWindows(File file) async {
    final ver = await win.WebviewController.getWebViewVersion();
    if (ver == null) {
      if (!mounted) return;
      setState(() {
        _error =
            '3D path needs WebView2 Runtime.\n'
            'Install it, then reopen this page.';
      });
      return;
    }

    final controller = win.WebviewController();
    await controller.initialize();
    await controller.setBackgroundColor(const Color(0xFF141414));
    _winLoadSub = controller.loadingState.listen((state) {
      if (state == win.LoadingState.navigationCompleted) {
        _ready = true;
        _pushAll();
      }
    });
    await controller.loadUrl(Uri.file(file.path).toString());
    if (!mounted) {
      await controller.dispose();
      return;
    }
    setState(() {
      _winController = controller;
      _error = null;
    });
  }

  Future<void> _bootMobile(File file) async {
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF141414))
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            _ready = true;
            _pushAll();
          },
        ),
      );

    await controller.loadFile(file.path);
    if (!mounted) return;
    setState(() {
      _mobileController = controller;
      _error = null;
    });
  }

  @override
  void didUpdateWidget(covariant FlightPath3dHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_samePath(oldWidget.points, widget.points)) {
      _pushPath();
    }
    if (!_samePath(oldWidget.altHoldMarks, widget.altHoldMarks) ||
        !_samePath(oldWidget.posHoldMarks, widget.posHoldMarks)) {
      _pushMarks();
    }
    _pushCraft();
  }

  void _runJs(String js) {
    if (!_ready) return;
    final mobile = _mobileController;
    if (mobile != null) {
      mobile.runJavaScript(js);
      return;
    }
    final winC = _winController;
    if (winC != null && winC.value.isInitialized) {
      unawaited(winC.executeScript(js));
    }
  }

  static bool _samePath(List<List<double>> a, List<List<double>> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    if (a.isEmpty) return true;
    final la = a.last;
    final lb = b.last;
    return la[0] == lb[0] && la[1] == lb[1] && la[2] == lb[2];
  }

  void _pushPath() {
    if (!_ready) return;
    final pts = widget.points;
    if (pts.length < 2) {
      _runJs('window.clearPath && window.clearPath();');
      return;
    }
    _runJs('window.setPath && window.setPath(${jsonEncode(pts)});');
  }

  void _pushCraft() {
    if (!_ready) return;
    _runJs(
      'window.setCraft && window.setCraft('
      '${widget.eastM}, ${widget.northM}, ${widget.upM}, '
      '${widget.yawDeg}, ${widget.speedMs});',
    );
  }

  void _pushMarks() {
    if (!_ready) return;
    _runJs(
      'window.setEventMarks && window.setEventMarks('
      '${jsonEncode(widget.altHoldMarks)}, ${jsonEncode(widget.posHoldMarks)});',
    );
  }

  void _pushAll() {
    _pushPath();
    _pushMarks();
    _pushCraft();
  }

  void resetCamera() {
    _runJs('window.resetCamera && window.resetCamera();');
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return ColoredBox(
        color: const Color(0xFF141414),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFFE8EEF2), fontSize: 13),
            ),
          ),
        ),
      );
    }

    final winC = _winController;
    if (winC != null) {
      return win.Webview(winC);
    }

    final c = _mobileController;
    if (c == null) {
      return const ColoredBox(
        color: Color(0xFF141414),
        child: Center(
          child: SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Color(0xFFF5C518),
            ),
          ),
        ),
      );
    }

    return WebViewWidget(
      controller: c,
      gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
        Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
        Factory<ScaleGestureRecognizer>(ScaleGestureRecognizer.new),
        Factory<HorizontalDragGestureRecognizer>(
          HorizontalDragGestureRecognizer.new,
        ),
        Factory<VerticalDragGestureRecognizer>(
          VerticalDragGestureRecognizer.new,
        ),
      },
    );
  }
}
