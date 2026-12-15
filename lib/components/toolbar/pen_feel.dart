import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/pen.dart';

/// A ready-made pen character, applied with [apply].
class const PenFeelPreset({
  required final String name,
  required final double thinning,
  required final double streamline,
  required final double smoothing,
  required final bool tapered,
}) {
  void apply(StrokeOptions options) {
    options
      ..thinning = thinning
      ..streamline = streamline
      ..smoothing = smoothing;
    options.start
      ..taperEnabled = tapered
      ..customTaper = null;
    options.end
      ..taperEnabled = tapered
      ..customTaper = null;
  }

  bool matches(StrokeOptions options) =>
      (options.thinning - thinning).abs() < 0.01 &&
      (options.streamline - streamline).abs() < 0.01 &&
      (options.smoothing - smoothing).abs() < 0.01 &&
      options.start.taperEnabled == tapered &&
      options.end.taperEnabled == tapered;

  static const presets = [
    PenFeelPreset(
      name: 'Fine liner',
      thinning: 0.15,
      streamline: 0.45,
      smoothing: 0.35,
      tapered: false,
    ),
    PenFeelPreset(
      name: 'Fountain',
      thinning: 0.5,
      streamline: 0.5,
      smoothing: 0.5,
      tapered: false,
    ),
    PenFeelPreset(
      name: 'Brush',
      thinning: 0.75,
      streamline: 0.6,
      smoothing: 0.6,
      tapered: true,
    ),
    PenFeelPreset(
      name: 'Sketch',
      thinning: 0.6,
      streamline: 0.2,
      smoothing: 0.25,
      tapered: true,
    ),
  ];
}

/// Opens the "Pen feel" settings for [pen].
Future<void> showPenFeelDialog(BuildContext context, Pen pen) => showDialog(
  context: context,
  builder: (context) => _PenFeelDialog(pen: pen),
);

class _PenFeelDialog extends StatefulWidget {
  const new({required this.pen});

  final Pen pen;

  @override
  State<_PenFeelDialog> createState() => _PenFeelDialogState();
}

class _PenFeelDialogState extends State<_PenFeelDialog> {
  Pen get pen => widget.pen;
  StrokeOptions get options => pen.options;
  bool get usesPressure => pen.pressureEnabled && pen is! Highlighter;

  @override
  Widget build(BuildContext context) {
    final textTheme = TextTheme.of(context);
    return AlertDialog(
      title: Text('${pen.name} feel'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .start,
            children: [
              _StrokePreview(pen: pen),
              const SizedBox(height: 16),
              if (usesPressure) ...[
                Text('Style', style: textTheme.titleSmall),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final preset in PenFeelPreset.presets)
                      ChoiceChip(
                        label: Text(preset.name),
                        selected: preset.matches(options),
                        onSelected: (_) =>
                            setState(() => preset.apply(options)),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
              ],
              _LabeledSlider(
                label: 'Stabilization',
                help: 'Steadier lines that lag a little behind the pen',
                value: options.streamline,
                max: 0.95,
                onChanged: (v) => setState(() => options.streamline = v),
              ),
              _LabeledSlider(
                label: 'Smoothing',
                help: 'Rounder, less jittery edges',
                value: options.smoothing,
                onChanged: (v) => setState(() => options.smoothing = v),
              ),
              if (usesPressure) ...[
                _LabeledSlider(
                  label: 'Pressure sensitivity',
                  help: 'How much the line width follows your pressure',
                  value: options.thinning,
                  max: 0.9,
                  onChanged: (v) => setState(() => options.thinning = v),
                ),
                SwitchListTile(
                  contentPadding: .zero,
                  title: const Text('Tapered ends'),
                  subtitle: const Text('Thin start and finish, like ink'),
                  value: options.start.taperEnabled && options.end.taperEnabled,
                  onChanged: (v) => setState(() {
                    options.start
                      ..taperEnabled = v
                      ..customTaper = null;
                    options.end
                      ..taperEnabled = v
                      ..customTaper = null;
                  }),
                ),
                const SizedBox(height: 8),
                Text('Pressure curve', style: textTheme.titleSmall),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'soft', label: Text('Soft')),
                    ButtonSegment(value: 'normal', label: Text('Normal')),
                    ButtonSegment(value: 'firm', label: Text('Firm')),
                  ],
                  selected: {stows.pressureCurve.value},
                  onSelectionChanged: (v) =>
                      setState(() => stows.pressureCurve.value = v.first),
                ),
                const SizedBox(height: 4),
                Text(
                  'Soft: light touch gives bold lines. Firm: press harder.',
                  style: textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
      ],
    );
  }
}

class const _LabeledSlider({
  required final String label,
  required final String help,
  required final double value,
  final double max = 1,
  required final ValueChanged<double> onChanged,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final textTheme = TextTheme.of(context);
    return Column(
      crossAxisAlignment: .start,
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: textTheme.titleSmall)),
            Text('${(value * 100).round()}%'),
          ],
        ),
        Text(help, style: textTheme.bodySmall),
        Slider(
          value: value.clamp(0, max),
          max: max,
          onChanged: (v) => onChanged((v * 100).round() / 100),
        ),
      ],
    );
  }
}

/// A sample handwriting stroke drawn with the pen's current settings.
class const _StrokePreview({required final Pen pen}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 90,
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: .circular(12),
        border: .all(color: ColorScheme.of(context).outlineVariant),
      ),
      child: CustomPaint(
        painter: _StrokePreviewPainter(
          options: pen.options.copyWith(),
          pressureEnabled: pen.pressureEnabled,
          color: pen.color,
          curve: stows.pressureCurve.value,
        ),
      ),
    );
  }
}

class _StrokePreviewPainter extends CustomPainter {
  new({
    required this.options,
    required this.pressureEnabled,
    required this.color,
    required this.curve,
  });

  final StrokeOptions options;
  final bool pressureEnabled;
  final Color color;
  final String curve;

  @override
  void paint(Canvas canvas, Size size) {
    const n = 120;
    final points = <PointVector>[];
    for (var i = 0; i <= n; i++) {
      final t = i / n;
      final x = 20 + t * (size.width - 40);
      // A loopy, handwriting-like path.
      final y =
          size.height / 2 +
          sin(t * pi * 5) * size.height * 0.22 +
          sin(t * pi * 13) * size.height * 0.05;
      // Pressure that rises and falls like a real stroke.
      final pressure = Pen.applyPressureCurve(
        0.2 + 0.75 * sin(t * pi) * (0.75 + 0.25 * sin(t * pi * 6)).abs(),
      );
      points.add(PointVector(x, y, pressureEnabled ? pressure : null));
    }
    final outline = getStroke(
      points,
      options: options.copyWith(isComplete: true, simulatePressure: false),
    );
    if (outline.isEmpty) return;
    final path = Path()..addPolygon(outline, true);
    canvas.drawPath(path, Paint()..color = color.withValues(alpha: 1));
  }

  @override
  bool shouldRepaint(_StrokePreviewPainter old) => true;
}
