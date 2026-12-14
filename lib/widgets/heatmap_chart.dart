import 'package:material_ui/material_ui.dart';

import '../providers/theme_provider.dart';

class HeatmapChart extends StatefulWidget {
  /// key 格式: 'yyyy-MM-dd', value: 当日复习次数
  final Map<String, int> dailyCounts;

  const HeatmapChart({
    super.key,
    required this.dailyCounts,
  });

  @override
  State<HeatmapChart> createState() => _HeatmapChartState();
}

class _HeatmapChartState extends State<HeatmapChart> {
  String? _selectedDate;
  int? _selectedCount;

  List<MapEntry<DateTime, int>> _buildOrderedEntries() {
    final List<MapEntry<DateTime, int>> list = [];
    widget.dailyCounts.forEach((key, count) {
      final parts = key.split('-');
      if (parts.length == 3) {
        final dt = DateTime(
          int.parse(parts[0]),
          int.parse(parts[1]),
          int.parse(parts[2]),
        );
        list.add(MapEntry(dt, count));
      }
    });
    list.sort((a, b) => a.key.compareTo(b.key));
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final entries = _buildOrderedEntries();
    // 同步纸墨书房 / 深夜台灯靛蓝渐变 5 阶色板
    final palette = context.palette.heatmapScale;

    if (entries.isEmpty) {
      return const SizedBox(
        height: 120,
        child: Center(child: Text('暂无学习记录')),
      );
    }

    // 对齐第一天所在周的周一（weekday: 1=Mon..7=Sun）
    final firstDay = entries.first.key;
    final leadingEmpty = firstDay.weekday - 1;
    final totalCells = leadingEmpty + entries.length;
    final columns = (totalCells / 7).ceil();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_selectedDate != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              '$_selectedDate：复习 ${_selectedCount ?? 0} 次',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
            ),
          ),
        LayoutBuilder(
          builder: (context, constraints) {
            const double spacing = 4.0;
            const double weekdayLabelWidth = 24.0;
            final availableWidth =
                (constraints.maxWidth - weekdayLabelWidth).clamp(120.0, 1200.0);
            final cellSize = ((availableWidth - (columns - 1) * spacing) /
                    columns)
                .clamp(12.0, 22.0);
            final chartHeight = 7 * cellSize + 6 * spacing;
            final chartWidth = columns * cellSize + (columns - 1) * spacing;

            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: weekdayLabelWidth,
                  height: chartHeight,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('一', style: _labelStyle(context)),
                      Text('三', style: _labelStyle(context)),
                      Text('五', style: _labelStyle(context)),
                      Text('日', style: _labelStyle(context)),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    reverse: true,
                    child: GestureDetector(
                      onTapDown: (details) {
                        final dx = details.localPosition.dx;
                        final dy = details.localPosition.dy;
                        final col = (dx / (cellSize + spacing)).floor();
                        final row = (dy / (cellSize + spacing)).floor();
                        if (col >= 0 &&
                            col < columns &&
                            row >= 0 &&
                            row < 7) {
                          final index = col * 7 + row - leadingEmpty;
                          if (index >= 0 && index < entries.length) {
                            final hit = entries[index];
                            final dateStr =
                                '${hit.key.year}-${hit.key.month.toString().padLeft(2, '0')}-${hit.key.day.toString().padLeft(2, '0')}';
                            setState(() {
                              _selectedDate = dateStr;
                              _selectedCount = hit.value;
                            });
                          }
                        }
                      },
                      child: CustomPaint(
                        size: Size(chartWidth, chartHeight),
                        painter: _HeatmapPainter(
                          entries: entries,
                          leadingEmpty: leadingEmpty,
                          columns: columns,
                          cellSize: cellSize,
                          spacing: spacing,
                          palette: palette,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Text('少', style: _labelStyle(context)),
            const SizedBox(width: 6),
            for (final color in palette)
              Container(
                width: 12,
                height: 12,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            const SizedBox(width: 4),
            Text('多', style: _labelStyle(context)),
          ],
        ),
      ],
    );
  }

  TextStyle? _labelStyle(BuildContext context) {
    return Theme.of(context).textTheme.labelSmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontSize: 11,
        );
  }
}

class _HeatmapPainter extends CustomPainter {
  final List<MapEntry<DateTime, int>> entries;
  final int leadingEmpty;
  final int columns;
  final double cellSize;
  final double spacing;
  final List<Color> palette;

  _HeatmapPainter({
    required this.entries,
    required this.leadingEmpty,
    required this.columns,
    required this.cellSize,
    required this.spacing,
    required this.palette,
  });

  Color _resolveColor(int count) {
    if (count <= 0) return palette[0];
    if (count <= 5) return palette[1];
    if (count <= 15) return palette[2];
    if (count <= 30) return palette[3];
    return palette[4];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;
    final radius = Radius.circular(cellSize * 0.22);

    for (int i = 0; i < entries.length; i++) {
      final cellIndex = leadingEmpty + i;
      final col = cellIndex ~/ 7;
      final row = cellIndex % 7;

      final left = col * (cellSize + spacing);
      final top = row * (cellSize + spacing);
      final rect = Rect.fromLTWH(left, top, cellSize, cellSize);

      paint.color = _resolveColor(entries[i].value);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, radius), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _HeatmapPainter oldDelegate) {
    return oldDelegate.entries != entries ||
        oldDelegate.palette != palette ||
        oldDelegate.cellSize != cellSize;
  }
}
