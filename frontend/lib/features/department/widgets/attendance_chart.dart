import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

// Design system
import 'package:fahhhh/core/theme_data/app_colors.dart';

/// Series data structure for multi-line comparison charts.
class AttendanceSeries {
  final String name;
  final Color color;
  final Map<int, List<double>> data; // filterIndex -> values
  final int? average;
  final bool defaultVisible;

  const AttendanceSeries({
    required this.name,
    required this.color,
    required this.data,
    this.average,
    this.defaultVisible = true,
  });
}

/// Attendance chart matching Figma node 2180:18428, supporting both
/// single-line area charts and multi-line comparison charts with dynamic X-axis (1w, 1m, All) and 0-100 Y-axis.
class AttendanceChart extends StatefulWidget {
  final int initialFilterIndex;
  final ValueChanged<int>? onFilterChanged;
  final Map<int, List<double>>? customData;
  final Map<int, int>? customAverages;
  final Map<int, List<String>>? customLabels;
  final double height;
  final EdgeInsetsGeometry? margin;

  // Comparison mode parameters
  final bool isComparison;
  final List<AttendanceSeries>? seriesList;

  const AttendanceChart({
    super.key,
    this.initialFilterIndex = 1, // Default to 1m
    this.onFilterChanged,
    this.customData,
    this.customAverages,
    this.customLabels,
    this.height = 212,
    this.margin,
    this.isComparison = false,
    this.seriesList,
  });

  // Default single-line data sets mapped to filter index:
  // 0 (1w): 7 days
  // 1 (1m): 4 weeks
  // 2 (All): 6 months
  static const Map<int, List<double>> defaultData = {
    0: [82.0, 88.0, 85.0, 92.0, 90.0, 86.0, 89.0], // 1w
    1: [80.0, 84.0, 78.0, 85.0],                  // 1m
    2: [75.0, 82.0, 80.0, 88.0, 85.0, 90.0],      // All
  };

  static const Map<int, int> defaultAverages = {
    0: 86,
    1: 80,
    2: 83,
  };

  // Default comparison series if none provided
  static List<AttendanceSeries> get defaultComparisonSeries => [
        AttendanceSeries(
          name: 'CS-A',
          color: AppColors.primary, // #136BB3
          data: {
            0: [82.0, 88.0, 85.0, 92.0, 90.0, 86.0, 89.0],
            1: [80.0, 84.0, 78.0, 85.0],
            2: [75.0, 82.0, 80.0, 88.0, 85.0, 90.0],
          },
          average: 84,
        ),
        AttendanceSeries(
          name: 'CS-B',
          color: AppColors.success, // #48AE8C
          data: {
            0: [88.0, 85.0, 91.0, 89.0, 87.0, 94.0, 91.0],
            1: [85.0, 88.0, 82.0, 90.0],
            2: [80.0, 86.0, 84.0, 92.0, 89.0, 93.0],
          },
          average: 88,
        ),
        AttendanceSeries(
          name: 'CS-C',
          color: AppColors.warning, // #D0B238
          data: {
            0: [75.0, 79.0, 77.0, 82.0, 80.0, 78.0, 80.0],
            1: [74.0, 78.0, 75.0, 81.0],
            2: [70.0, 76.0, 75.0, 80.0, 78.0, 82.0],
          },
          average: 78,
        ),
      ];

  @override
  State<AttendanceChart> createState() => _AttendanceChartState();
}

class _AttendanceChartState extends State<AttendanceChart>
    with TickerProviderStateMixin {
  late int _selectedFilter;
  late AnimationController _revealController;
  late Animation<double> _revealAnimation;

  late List<double> _currentValues;
  late List<List<double>> _currentSeriesValues;
  final Set<int> _hiddenSeriesIndices = {};

  late int _targetAverage;
  int? _activeTouchIndex;

  @override
  void initState() {
    super.initState();
    _selectedFilter = widget.initialFilterIndex;

    if (widget.isComparison) {
      final seriesList = widget.seriesList ?? AttendanceChart.defaultComparisonSeries;
      _currentSeriesValues = seriesList.map((s) => List<double>.from(_getDataForSeries(s, _selectedFilter))).toList();
      final avg = _getComparisonAverage(_selectedFilter);
      _targetAverage = avg;
    } else {
      _currentValues = List<double>.from(_getDataForFilter(_selectedFilter));
      final avg = _getAttendanceAverageForFilter(_selectedFilter);
      _targetAverage = avg;
    }

    _revealController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );
    _revealAnimation = CurvedAnimation(
      parent: _revealController,
      curve: Curves.easeOutCubic,
    );

    _revealController.forward();
  }

  @override
  void didUpdateWidget(covariant AttendanceChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.isComparison &&
        (oldWidget.customData != widget.customData ||
            oldWidget.customAverages != widget.customAverages)) {
      _currentValues = List<double>.from(_getDataForFilter(_selectedFilter));
      _targetAverage = _getAttendanceAverageForFilter(_selectedFilter);
      _activeTouchIndex = null;
    }
  }

  @override
  void dispose() {
    _revealController.dispose();
    super.dispose();
  }

  List<String> get _currentXLabels {
    final labels = widget.customLabels?[_selectedFilter];
    if (labels != null) return labels;
    switch (_selectedFilter) {
      case 0:
        return ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']; // 1w
      case 1:
        return ['Wk 1', 'Wk 2', 'Wk 3', 'Wk 4'];                  // 1m
      case 2:
        return ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun'];        // All
      default:
        return ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
    }
  }

  List<double> _getDataForFilter(int filterIndex) {
    if (widget.customData != null &&
        widget.customData!.containsKey(filterIndex)) {
      return widget.customData![filterIndex]!;
    }
    return AttendanceChart.defaultData[filterIndex] ??
        AttendanceChart.defaultData[1]!;
  }

  List<double> _getDataForSeries(AttendanceSeries series, int filterIndex) {
    if (series.data.containsKey(filterIndex)) {
      return series.data[filterIndex]!;
    }
    return series.data[1] ?? [80.0, 84.0, 78.0, 85.0];
  }

  int _getAttendanceAverageForFilter(int filterIndex) {
    if (widget.customAverages != null &&
        widget.customAverages!.containsKey(filterIndex)) {
      return widget.customAverages![filterIndex]!;
    }
    final vals = _getDataForFilter(filterIndex);
    if (vals.isEmpty) return 80;
    return (vals.reduce((a, b) => a + b) / vals.length).round();
  }

  int _getComparisonAverage(int filterIndex) {
    final seriesList = widget.seriesList ?? AttendanceChart.defaultComparisonSeries;
    if (seriesList.isEmpty) return 80;
    double total = 0;
    int count = 0;
    for (int i = 0; i < seriesList.length; i++) {
      if (_hiddenSeriesIndices.contains(i)) continue;
      final s = seriesList[i];
      final vals = _getDataForSeries(s, filterIndex);
      if (vals.isNotEmpty) {
        total += vals.reduce((a, b) => a + b) / vals.length;
        count++;
      }
    }
    return count > 0 ? (total / count).round() : 80;
  }

  void _onSelectFilter(int index) {
    if (_selectedFilter == index) return;

    setState(() {
      _selectedFilter = index;

      if (widget.isComparison) {
        final seriesList = widget.seriesList ?? AttendanceChart.defaultComparisonSeries;
        _currentSeriesValues = seriesList.map((s) => List<double>.from(_getDataForSeries(s, index))).toList();
        _targetAverage = _getComparisonAverage(index);
      } else {
        _currentValues = List<double>.from(_getDataForFilter(index));
        _targetAverage = _getAttendanceAverageForFilter(index);
      }
      _activeTouchIndex = null;
    });

    widget.onFilterChanged?.call(index);
    _revealController.forward(from: 0.0);
  }

  @override
  Widget build(BuildContext context) {
    final hasNoAttendance = !widget.isComparison && _currentValues.isEmpty;
    final double cardHeight = widget.isComparison ? widget.height + 32 : widget.height;
    final seriesList = widget.seriesList ?? AttendanceChart.defaultComparisonSeries;

    return Container(
      height: cardHeight,
      margin: widget.margin ?? const EdgeInsets.symmetric(horizontal: 26),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: Colors.black, width: 1),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          // Header row (Average Attendance + Filter)
          SizedBox(
            height: 31.5,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  _gradientText('Average Attendance :'),
                  const SizedBox(width: 5),
                  _gradientText(
                    hasNoAttendance ? '—' : '$_targetAverage%',
                    fontWeight: FontWeight.bold,
                  ),
                  const Spacer(),
                  _FilterPill(
                    selectedIndex: _selectedFilter,
                    onSelected: _onSelectFilter,
                  ),
                ],
              ),
            ),
          ),

          // Box horizontal divider line
          Container(
            height: 1,
            color: Colors.black,
          ),

          // Chart Plot Area
          Expanded(
            child: hasNoAttendance
                ? const Center(child: Text('No attendance records for this period.'))
                : AnimatedBuilder(
              animation: _revealAnimation,
              builder: (context, _) {
                return LayoutBuilder(
                  builder: (context, constraints) {
                    final chartSize = Size(constraints.maxWidth, constraints.maxHeight);
                    return GestureDetector(
                      onTapDown: (details) =>
                          _handleTouch(details.localPosition, chartSize),
                      onHorizontalDragUpdate: (details) =>
                          _handleTouch(details.localPosition, chartSize),
                      onTapUp: (_) => _clearTouchWithDelay(),
                      onHorizontalDragEnd: (_) => _clearTouchWithDelay(),
                      child: CustomPaint(
                        size: chartSize,
                        painter: widget.isComparison
                            ? _AttendanceComparisonChartPainter(
                                series: seriesList,
                                currentValuesList: _currentSeriesValues,
                                hiddenIndices: _hiddenSeriesIndices,
                                xLabels: _currentXLabels,
                                revealProgress: _revealAnimation.value,
                                activeIndex: _activeTouchIndex,
                              )
                            : _AttendanceSplineChartPainter(
                                values: _currentValues,
                                xLabels: _currentXLabels,
                                revealProgress: _revealAnimation.value,
                                activeIndex: _activeTouchIndex,
                              ),
                      ),
                    );
                  },
                );
              },
            ),
          ),

          // Interactive Legend Pills for Comparison Mode
          if (widget.isComparison) ...[
            Container(
              height: 1,
              color: const Color(0xFFE6E6E6),
            ),
            Container(
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 12,
                runSpacing: 4,
                children: List.generate(seriesList.length, (index) {
                  final series = seriesList[index];
                  final isHidden = _hiddenSeriesIndices.contains(index);
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      setState(() {
                        if (isHidden) {
                          _hiddenSeriesIndices.remove(index);
                        } else {
                          if (_hiddenSeriesIndices.length < seriesList.length - 1) {
                            _hiddenSeriesIndices.add(index);
                          }
                        }
                        _targetAverage = _getComparisonAverage(_selectedFilter);
                      });
                    },
                    child: Opacity(
                      opacity: isHidden ? 0.35 : 1.0,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              color: series.color,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            series.name,
                            style: GoogleFonts.inter(
                              fontSize: 11.2,
                              fontWeight: FontWeight.w500,
                              color: isHidden ? const Color(0xFFA3A3A3) : Colors.black,
                              decoration: isHidden ? TextDecoration.lineThrough : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _handleTouch(Offset localPos, Size size) {
    const plotLeft = 24.0;
    final plotRight = size.width - 12.0;
    final plotWidth = plotRight - plotLeft;

    if (localPos.dx < plotLeft - 10 || localPos.dx > plotRight + 10) {
      setState(() => _activeTouchIndex = null);
      return;
    }

    final length = widget.isComparison && _currentSeriesValues.isNotEmpty
        ? _currentSeriesValues.first.length
        : _currentValues.length;

    final double step = plotWidth / (length > 1 ? length - 1 : 1);
    final double relativeX = (localPos.dx - plotLeft).clamp(0.0, plotWidth);
    final int nearestIndex = (relativeX / step).round().clamp(0, length - 1);

    setState(() {
      _activeTouchIndex = nearestIndex;
    });
  }

  void _clearTouchWithDelay() {
    Future.delayed(const Duration(milliseconds: 1500), () {
      if (mounted && _activeTouchIndex != null) {
        setState(() => _activeTouchIndex = null);
      }
    });
  }
}

/// Gradient text shader matching Figma's gradient fill
Widget _gradientText(String text, {FontWeight fontWeight = FontWeight.w400}) {
  return ShaderMask(
    shaderCallback: (bounds) => const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Colors.black, AppColors.textSecondary],
    ).createShader(bounds),
    child: Text(
      text,
      style: GoogleFonts.poppins(
        fontSize: 12.8,
        fontWeight: fontWeight,
        color: Colors.white,
      ),
    ),
  );
}

/// Filter pill: 1w | 1m | All
class _FilterPill extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  const _FilterPill({
    required this.selectedIndex,
    required this.onSelected,
  });

  static const List<String> _options = ['1w', '1m', 'All'];

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 21,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: Colors.black, width: 1),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(_options.length, (index) {
          final bool isSelected = index == selectedIndex;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onSelected(index),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 25,
              height: 15,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(
                color: isSelected ? const Color(0xFFC7C7C7) : Colors.transparent,
                border: isSelected
                    ? Border.all(color: const Color(0xFF7C7C7C), width: 0.5)
                    : null,
                borderRadius: BorderRadius.circular(2),
              ),
              alignment: Alignment.center,
              child: _gradientFilterText(
                _options[index],
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _gradientFilterText(String text, {FontWeight fontWeight = FontWeight.w400}) {
    return ShaderMask(
      shaderCallback: (bounds) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.black, AppColors.textSecondary],
      ).createShader(bounds),
      child: Text(
        text,
        style: GoogleFonts.poppins(
          fontSize: 11.5,
          fontWeight: fontWeight,
          color: Colors.white,
          height: 1.0,
        ),
      ),
    );
  }
}

/// Custom painter rendering multi-line comparison chart on 0-100% scale with dynamic X labels.
class _AttendanceComparisonChartPainter extends CustomPainter {
  final List<AttendanceSeries> series;
  final List<List<double>> currentValuesList;
  final Set<int> hiddenIndices;
  final List<String> xLabels;
  final double revealProgress;
  final int? activeIndex;

  _AttendanceComparisonChartPainter({
    required this.series,
    required this.currentValuesList,
    required this.hiddenIndices,
    required this.xLabels,
    required this.revealProgress,
    this.activeIndex,
  });

  static const List<String> _yLabels = ['100', '75', '50', '25', '0'];

  static const double _minValue = 0.0;
  static const double _maxValue = 100.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (series.isEmpty || currentValuesList.isEmpty) return;

    const double plotLeft = 28.0;
    final double plotRight = size.width - 12.0;
    const double plotTop = 16.0;
    final double plotBottom = size.height - 24.0;
    final double plotWidth = plotRight - plotLeft;
    final double plotHeight = plotBottom - plotTop;

    final gridPaint = Paint()
      ..color = const Color(0xFFE6E6E6)
      ..strokeWidth = 0.98;

    final yLabelStyle = GoogleFonts.inter(
      fontSize: 9.2,
      color: const Color(0xFFA3A3A3),
      fontWeight: FontWeight.normal,
    );

    // 1. Draw Horizontal Grid Lines and Y-Axis Labels (0-100)
    for (int i = 0; i < _yLabels.length; i++) {
      final double y = plotTop + (plotHeight * i / (_yLabels.length - 1));
      canvas.drawLine(Offset(plotLeft, y), Offset(plotRight, y), gridPaint);

      final tp = _textPainter(_yLabels[i], yLabelStyle);
      tp.paint(canvas, Offset(plotLeft - tp.width - 4, y - tp.height / 2));
    }

    // 2. Draw Vertical Grid Lines & Dynamic X-Axis Labels
    final int dataLength = currentValuesList.first.length;
    final double xStep = plotWidth / (dataLength > 1 ? dataLength - 1 : 1);
    for (int i = 0; i < dataLength; i++) {
      final double x = plotLeft + i * xStep;
      canvas.drawLine(Offset(x, plotTop), Offset(x, plotBottom), gridPaint);

      if (i < xLabels.length) {
        final tp = _textPainter(xLabels[i], yLabelStyle);
        tp.paint(canvas, Offset(x - tp.width / 2, plotBottom + 6));
      }
    }

    // 3. Draw each visible series line
    final Map<int, List<Offset>> seriesPointsMap = {};

    for (int sIdx = 0; sIdx < series.length; sIdx++) {
      if (hiddenIndices.contains(sIdx)) continue;
      final values = currentValuesList[sIdx];
      final List<Offset> points = [];

      for (int i = 0; i < values.length; i++) {
        final double x = plotLeft + i * xStep;
        final double animatedVal = _minValue + (values[i] - _minValue) * revealProgress;
        final double y = _yForValue(animatedVal, plotTop, plotBottom);
        points.add(Offset(x, y));
      }

      if (points.isEmpty) continue;
      seriesPointsMap[sIdx] = points;

      if (points.length < 2) {
        // Draw single point if only 1 data point
        final pt = points.first;
        final dotPaint = Paint()..color = series[sIdx].color..style = PaintingStyle.fill;
        canvas.drawCircle(pt, 4.0, dotPaint);
        continue;
      }

      final Path splinePath = _buildSplinePath(points);

      final strokePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.96
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = series[sIdx].color;

      canvas.drawPath(splinePath, strokePaint);
    }

    // 4. Interactive Touch / Scrub Indicator and Tooltip for Comparison
    if (activeIndex != null && activeIndex! >= 0 && activeIndex! < dataLength) {
      final double activeX = plotLeft + activeIndex! * xStep;

      final linePaint = Paint()
        ..color = Colors.black.withValues(alpha: 0.3)
        ..strokeWidth = 1.0;

      double curY = plotTop;
      const dashHeight = 4.0;
      const dashGap = 3.0;
      while (curY < plotBottom) {
        canvas.drawLine(
          Offset(activeX, curY),
          Offset(activeX, (curY + dashHeight).clamp(plotTop, plotBottom)),
          linePaint,
        );
        curY += dashHeight + dashGap;
      }

      List<String> tooltipLines = [activeIndex! < xLabels.length ? xLabels[activeIndex!] : 'Item'];
      for (int sIdx = 0; sIdx < series.length; sIdx++) {
        if (hiddenIndices.contains(sIdx)) continue;
        if (!seriesPointsMap.containsKey(sIdx)) continue;
        final points = seriesPointsMap[sIdx]!;
        if (activeIndex! < points.length) {
          final pt = points[activeIndex!];
          final val = currentValuesList[sIdx][activeIndex!];

          final ringPaint = Paint()..color = Colors.white..style = PaintingStyle.fill;
          final dotPaint = Paint()..color = series[sIdx].color..style = PaintingStyle.fill;
          canvas.drawCircle(pt, 4.5, ringPaint);
          canvas.drawCircle(pt, 3.2, dotPaint);

          tooltipLines.add('${series[sIdx].name}: ${val.toStringAsFixed(1)}%');
        }
      }

      if (tooltipLines.length > 1) {
        _drawComparisonTooltip(canvas, activeX, plotTop, plotBottom, tooltipLines);
      }
    }
  }

  double _yForValue(double val, double plotTop, double plotBottom) {
    final double clamped = val.clamp(_minValue, _maxValue);
    final double ratio = (clamped - _minValue) / (_maxValue - _minValue);
    return plotBottom - (ratio * (plotBottom - plotTop));
  }

  Path _buildSplinePath(List<Offset> pts) {
    final Path path = Path();
    if (pts.isEmpty) return path;

    path.moveTo(pts.first.dx, pts.first.dy);
    if (pts.length == 1) return path;

    for (int i = 0; i < pts.length - 1; i++) {
      final p0 = i > 0 ? pts[i - 1] : pts[i];
      final p1 = pts[i];
      final p2 = pts[i + 1];
      final p3 = i < pts.length - 2 ? pts[i + 2] : p2;

      final cp1 = Offset(
        p1.dx + (p2.dx - p0.dx) / 5.5,
        p1.dy + (p2.dy - p0.dy) / 5.5,
      );
      final cp2 = Offset(
        p2.dx - (p3.dx - p1.dx) / 5.5,
        p2.dy - (p3.dy - p1.dy) / 5.5,
      );

      path.cubicTo(cp1.dx, cp1.dy, cp2.dx, cp2.dy, p2.dx, p2.dy);
    }
    return path;
  }

  void _drawComparisonTooltip(
    Canvas canvas,
    double xPos,
    double plotTop,
    double plotBottom,
    List<String> lines,
  ) {
    final textPainters = lines.map((l) => _textPainter(
          l,
          GoogleFonts.inter(
            fontSize: 9.0,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        )).toList();

    const hPad = 6.0;
    const vPad = 4.0;
    double maxW = 0;
    double totalH = 0;
    for (final tp in textPainters) {
      if (tp.width > maxW) maxW = tp.width;
      totalH += tp.height + 2.0;
    }
    totalH -= 2.0;

    final badgeWidth = maxW + hPad * 2;
    final badgeHeight = totalH + vPad * 2;

    double badgeY = plotTop + 10;
    final double badgeX = (xPos - badgeWidth / 2).clamp(24.0, 320.0);

    final badgeRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(badgeX, badgeY, badgeWidth, badgeHeight),
      const Radius.circular(5),
    );

    final badgeBgPaint = Paint()
      ..color = AppColors.navBar
      ..style = PaintingStyle.fill;
    canvas.drawRRect(badgeRect, badgeBgPaint);

    double currentY = badgeY + vPad;
    for (final tp in textPainters) {
      tp.paint(canvas, Offset(badgeX + hPad, currentY));
      currentY += tp.height + 2.0;
    }
  }

  TextPainter _textPainter(String text, TextStyle style) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    return tp;
  }

  @override
  bool shouldRepaint(covariant _AttendanceComparisonChartPainter oldDelegate) {
    return oldDelegate.revealProgress != revealProgress ||
        oldDelegate.activeIndex != activeIndex ||
        oldDelegate.currentValuesList != currentValuesList ||
        oldDelegate.hiddenIndices != hiddenIndices ||
        oldDelegate.xLabels != xLabels;
  }
}

/// Custom painter rendering single-line chart on 0-100% scale with dynamic X labels.
class _AttendanceSplineChartPainter extends CustomPainter {
  final List<double> values;
  final List<String> xLabels;
  final double revealProgress;
  final int? activeIndex;

  _AttendanceSplineChartPainter({
    required this.values,
    required this.xLabels,
    required this.revealProgress,
    this.activeIndex,
  });

  static const List<String> _yLabels = ['100', '75', '50', '25', '0'];

  static const double _minValue = 0.0;
  static const double _maxValue = 100.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;

    const double plotLeft = 28.0;
    final double plotRight = size.width - 12.0;
    const double plotTop = 16.0;
    final double plotBottom = size.height - 24.0;
    final double plotWidth = plotRight - plotLeft;
    final double plotHeight = plotBottom - plotTop;

    final gridPaint = Paint()
      ..color = const Color(0xFFE6E6E6)
      ..strokeWidth = 0.98;

    final yLabelStyle = GoogleFonts.inter(
      fontSize: 9.2,
      color: const Color(0xFFA3A3A3),
      fontWeight: FontWeight.normal,
    );

    // 1. Draw Horizontal Grid Lines and Y-Axis Labels (0-100)
    for (int i = 0; i < _yLabels.length; i++) {
      final double y = plotTop + (plotHeight * i / (_yLabels.length - 1));
      canvas.drawLine(Offset(plotLeft, y), Offset(plotRight, y), gridPaint);

      final tp = _textPainter(_yLabels[i], yLabelStyle);
      tp.paint(canvas, Offset(plotLeft - tp.width - 4, y - tp.height / 2));
    }

    // 2. Draw Vertical Grid Lines & Dynamic X-Axis Labels
    final double xStep = plotWidth / (values.length > 1 ? values.length - 1 : 1);
    for (int i = 0; i < values.length; i++) {
      final double x = plotLeft + i * xStep;
      canvas.drawLine(Offset(x, plotTop), Offset(x, plotBottom), gridPaint);

      if (i < xLabels.length) {
        final tp = _textPainter(xLabels[i], yLabelStyle);
        tp.paint(canvas, Offset(x - tp.width / 2, plotBottom + 6));
      }
    }

    // 3. Compute Points for the Spline
    final List<Offset> points = [];
    for (int i = 0; i < values.length; i++) {
      final double x = plotLeft + i * xStep;
      final double animatedVal = _minValue + (values[i] - _minValue) * revealProgress;
      final double y = _yForValue(animatedVal, plotTop, plotBottom);
      points.add(Offset(x, y));
    }

    if (points.isEmpty) return;

    if (points.length < 2) {
      final pt = points.first;
      final dotPaint = Paint()..color = AppColors.primary..style = PaintingStyle.fill;
      canvas.drawCircle(pt, 4.0, dotPaint);
      return;
    }

    // 4. Construct Smooth Catmull-Rom Cubic Spline Path
    final Path splinePath = _buildSplinePath(points);

    // 5. Construct Area Path for Gradient Fill
    final Path areaPath = Path.from(splinePath)
      ..lineTo(points.last.dx, plotBottom)
      ..lineTo(points.first.dx, plotBottom)
      ..close();

    final glowPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = const Color(0xFF2E6EFD).withValues(alpha: 0.22 * revealProgress)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5.0);
    canvas.drawPath(areaPath, glowPaint);

    final areaPaint = Paint()
      ..style = PaintingStyle.fill
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          const Color(0xFF2E6EFD).withValues(alpha: 0.60 * revealProgress),
          AppColors.gradientTop.withValues(alpha: 0.40 * revealProgress),
          AppColors.gradientBottom.withValues(alpha: 0.15 * revealProgress),
          AppColors.gradientBottom.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.45, 0.85, 1.0],
      ).createShader(Rect.fromLTWH(plotLeft, plotTop, plotWidth, plotHeight));
    canvas.drawPath(areaPath, areaPaint);

    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.96
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          AppColors.gradientTop,
          AppColors.gradientBottom,
        ],
      ).createShader(Rect.fromLTWH(plotLeft, plotTop, plotWidth, plotHeight));

    canvas.drawPath(splinePath, strokePaint);

    if (activeIndex != null && activeIndex! >= 0 && activeIndex! < points.length) {
      _drawTouchIndicator(
        canvas,
        points[activeIndex!],
        plotTop,
        plotBottom,
        activeIndex! < xLabels.length ? xLabels[activeIndex!] : '',
        values[activeIndex!],
      );
    }
  }

  double _yForValue(double val, double plotTop, double plotBottom) {
    final double clamped = val.clamp(_minValue, _maxValue);
    final double ratio = (clamped - _minValue) / (_maxValue - _minValue);
    return plotBottom - (ratio * (plotBottom - plotTop));
  }

  Path _buildSplinePath(List<Offset> pts) {
    final Path path = Path();
    if (pts.isEmpty) return path;

    path.moveTo(pts.first.dx, pts.first.dy);
    if (pts.length == 1) return path;

    for (int i = 0; i < pts.length - 1; i++) {
      final p0 = i > 0 ? pts[i - 1] : pts[i];
      final p1 = pts[i];
      final p2 = pts[i + 1];
      final p3 = i < pts.length - 2 ? pts[i + 2] : p2;

      final cp1 = Offset(
        p1.dx + (p2.dx - p0.dx) / 5.5,
        p1.dy + (p2.dy - p0.dy) / 5.5,
      );
      final cp2 = Offset(
        p2.dx - (p3.dx - p1.dx) / 5.5,
        p2.dy - (p3.dy - p1.dy) / 5.5,
      );

      path.cubicTo(cp1.dx, cp1.dy, cp2.dx, cp2.dy, p2.dx, p2.dy);
    }
    return path;
  }

  void _drawTouchIndicator(
    Canvas canvas,
    Offset point,
    double plotTop,
    double plotBottom,
    String dayLabel,
    double value,
  ) {
    final linePaint = Paint()
      ..color = AppColors.primary.withValues(alpha: 0.4)
      ..strokeWidth = 1.0;

    double curY = plotTop;
    const dashHeight = 4.0;
    const dashGap = 3.0;
    while (curY < plotBottom) {
      canvas.drawLine(
        Offset(point.dx, curY),
        Offset(point.dx, (curY + dashHeight).clamp(plotTop, plotBottom)),
        linePaint,
      );
      curY += dashHeight + dashGap;
    }

    final ringPaint = Paint()..color = Colors.white..style = PaintingStyle.fill;
    final dotPaint = Paint()..color = AppColors.primary..style = PaintingStyle.fill;

    canvas.drawCircle(point, 5.0, ringPaint);
    canvas.drawCircle(point, 3.5, dotPaint);

    final tooltipText = '$dayLabel: ${value.toStringAsFixed(1)}%';
    final textPainter = _textPainter(
      tooltipText,
      GoogleFonts.inter(
        fontSize: 9.5,
        fontWeight: FontWeight.w600,
        color: Colors.white,
      ),
    );

    const horizontalPadding = 6.0;
    const verticalPadding = 3.0;
    final badgeWidth = textPainter.width + horizontalPadding * 2;
    final badgeHeight = textPainter.height + verticalPadding * 2;

    double badgeY = point.dy - badgeHeight - 8;
    if (badgeY < plotTop - 4) {
      badgeY = point.dy + 8;
    }
    final double badgeX = (point.dx - badgeWidth / 2).clamp(24.0, 320.0);

    final badgeRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(badgeX, badgeY, badgeWidth, badgeHeight),
      const Radius.circular(4),
    );

    final badgeBgPaint = Paint()
      ..color = AppColors.navBar
      ..style = PaintingStyle.fill;
    canvas.drawRRect(badgeRect, badgeBgPaint);

    textPainter.paint(
      canvas,
      Offset(badgeX + horizontalPadding, badgeY + verticalPadding),
    );
  }

  TextPainter _textPainter(String text, TextStyle style) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    return tp;
  }

  @override
  bool shouldRepaint(covariant _AttendanceSplineChartPainter oldDelegate) {
    return oldDelegate.revealProgress != revealProgress ||
        oldDelegate.activeIndex != activeIndex ||
        oldDelegate.values != values ||
        oldDelegate.xLabels != xLabels;
  }
}
