import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:provider/provider.dart';
import '../services/analytics_provider.dart';
import '../theme/app_theme.dart';

class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  String _selectedTab = "Pressure";

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final analytics = context.read<AnalyticsProvider>();
      if (!analytics.hasLoaded && !analytics.isLoading) {
        analytics.fetchHistoricalData();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: Consumer<AnalyticsProvider>(
          builder: (context, analytics, child) {
            if (analytics.isLoading) {
              return const Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircularProgressIndicator(color: AppTheme.primaryBlue),
                    SizedBox(height: 16),
                    Text(
                      'Loading historical data from Firebase...',
                      style: TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 16,
                      ),
                    ),
                  ],
                ),
              );
            }
            if (analytics.errorMessage != null) {
              return _buildErrorState(analytics);
            }
            if (analytics.logEntries.isEmpty) {
              return _buildEmptyState(analytics);
            }
            return _buildAnalyticsContent(analytics);
          },
        ),
      ),
    );
  }

  Widget _buildErrorState(AnalyticsProvider analytics) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, color: Colors.redAccent, size: 64),
            const SizedBox(height: 16),
            const Text(
              'Failed to load analytics',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: AppTheme.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              analytics.errorMessage!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppTheme.textSecondary,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: analytics.fetchHistoricalData,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry', style: TextStyle(fontSize: 17)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(AnalyticsProvider analytics) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.analytics_outlined,
              color: Colors.grey.shade400,
              size: 64,
            ),
            const SizedBox(height: 16),
            const Text(
              'No Historical Data',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: AppTheme.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'No log entries found.\nSensor data will appear here as it accumulates over time.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppTheme.textSecondary,
                fontSize: 16,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: analytics.fetchHistoricalData,
              icon: const Icon(Icons.refresh),
              label: const Text('Refresh', style: TextStyle(fontSize: 17)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAnalyticsContent(AnalyticsProvider analytics) {
    final entries = analytics.logEntries;
    final summary = analytics.computeSummary();

    return RefreshIndicator(
      onRefresh: analytics.fetchHistoricalData,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 100),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "Analytics",
              style: Theme.of(context).textTheme.displayMedium,
            ),
            const SizedBox(height: 4),
            Text(
              '${entries.length} historical readings',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 24),
            _buildTabSelector(),
            const SizedBox(height: 24),
            if (_selectedTab == "Pressure") ...[
              _buildSectionTitle("Monthly Pressure Anomalies"),
              const SizedBox(height: 16),
              _buildMonthlyAnomalyTrendChart("Pressure", entries),
              const SizedBox(height: 24),
              _buildSectionTitle("Weekly Pressure Anomalies"),
              const SizedBox(height: 16),
              _buildWeeklyAverageChart("Pressure", entries),
            ] else ...[
              _buildSectionTitle("Monthly Temperature Anomalies"),
              const SizedBox(height: 16),
              _buildMonthlyAnomalyTrendChart("Temperature", entries),
              const SizedBox(height: 24),
              _buildSectionTitle("Weekly Temperature Anomalies"),
              const SizedBox(height: 16),
              _buildWeeklyAverageChart("Temperature", entries),
            ],
            const SizedBox(height: 24),
            _buildSectionTitle("Data Summary"),
            const SizedBox(height: 16),
            _buildSummaryCard(summary),
          ],
        ),
      ),
    );
  }

  Widget _buildTabSelector() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.grey.shade200,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Expanded(child: _buildTabButton("Pressure")),
          Expanded(child: _buildTabButton("Temperature")),
        ],
      ),
    );
  }

  Widget _buildTabButton(String title) {
    final isSelected = _selectedTab == title;
    return GestureDetector(
      onTap: () => setState(() => _selectedTab = title),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: isSelected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          boxShadow: isSelected
              ? [
                  const BoxShadow(
                    color: Colors.black12,
                    blurRadius: 4,
                    offset: Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Center(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: isSelected ? AppTheme.primaryBlue : AppTheme.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: const TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.bold,
        color: AppTheme.textPrimary,
      ),
    );
  }

  /// Line chart showing monthly anomaly trends
  Widget _buildMonthlyAnomalyTrendChart(String type, List<LogEntry> entries) {
    final Map<int, double> monthlyMax = {};
    for (final entry in entries) {
      double? anomaly = type == "Pressure"
          ? entry.maxPressureAnomaly
          : entry.maxTempAnomaly;
      if (anomaly != null) {
        if (type == "Pressure" && anomaly > 100.0) anomaly = 100.0;
        if (type == "Temperature" && anomaly > 42.0) anomaly = 42.0;

        final month = entry.timestamp.month;
        if (!monthlyMax.containsKey(month) || anomaly > monthlyMax[month]!) {
          monthlyMax[month] = anomaly;
        }
      }
    }

    final spots = <FlSpot>[];
    for (int i = 1; i <= 12; i++) {
      if (monthlyMax.containsKey(i)) {
        spots.add(FlSpot(i.toDouble(), monthlyMax[i]!));
      }
    }

    const monthLabels = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final color =
        type == "Pressure" ? AppTheme.primaryBlue : Colors.deepOrange;
    final maxY = type == "Pressure" ? 100.0 : 42.0;
    final minY = type == "Pressure" ? 0.0 : 30.0;

    return Container(
      height: 300,
      padding: const EdgeInsets.fromLTRB(12, 24, 24, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: AppTheme.softShadow,
      ),
      child: spots.isEmpty
          ? Center(
              child: Text(
                'No $type anomalies detected',
                style: const TextStyle(
                  color: AppTheme.textSecondary,
                  fontSize: 16,
                ),
              ),
            )
          : LineChart(
              LineChartData(
                clipData: const FlClipData.all(),
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (value) =>
                      FlLine(color: Colors.grey.shade100, strokeWidth: 1),
                ),
                titlesData: FlTitlesData(
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      interval: 1,
                      getTitlesWidget: (value, meta) {
                        final idx = value.toInt() - 1;
                        if (idx < 0 || idx >= 12) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(top: 8.0),
                          child: Text(
                            monthLabels[idx],
                            style: const TextStyle(
                              color: AppTheme.textSecondary,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 38,
                      getTitlesWidget: (value, meta) => Text(
                        value.toStringAsFixed(0),
                        style: const TextStyle(
                          color: AppTheme.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                ),
                borderData: FlBorderData(show: false),
                minX: 1,
                maxX: 12,
                minY: minY,
                maxY: maxY,
                lineBarsData: [
                  LineChartBarData(
                    spots: spots,
                    isCurved: true,
                    color: color,
                    barWidth: 4,
                    isStrokeCapRound: true,
                    dotData: const FlDotData(show: true),
                    belowBarData: BarAreaData(
                      show: true,
                      color: color.withValues(alpha: 0.1),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  /// Bar chart showing weekly averages
  Widget _buildWeeklyAverageChart(String type, List<LogEntry> entries) {
    final Map<int, List<double>> weeklyData = {
      1: [],
      2: [],
      3: [],
      4: [],
      5: [],
      6: [],
      7: [],
    };
    for (final entry in entries) {
      double val =
          type == "Pressure" ? entry.avgPressure : entry.avgTemperature;
      if (val > 0) {
        if (type == "Pressure" && val > 100.0) val = 100.0;
        if (type == "Temperature" && val > 42.0) val = 42.0;

        weeklyData[entry.timestamp.weekday]!.add(val);
      }
    }

    const dayLabels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final color =
        type == "Pressure" ? AppTheme.primaryBlue : Colors.deepOrange;
    final maxY = type == "Pressure" ? 100.0 : 42.0;

    return Container(
      height: 300,
      padding: const EdgeInsets.fromLTRB(12, 24, 12, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: AppTheme.softShadow,
      ),
      child: BarChart(
        BarChartData(
          alignment: BarChartAlignment.spaceAround,
          maxY: maxY,
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipItem: (group, groupIndex, rod, rodIndex) {
                return BarTooltipItem(
                  '${dayLabels[group.x.toInt()]}\n${rod.toY.toStringAsFixed(1)} ${type == "Pressure" ? 'g/cm²' : '°C'}',
                  const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                );
              },
            ),
          ),
          titlesData: FlTitlesData(
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                getTitlesWidget: (value, meta) {
                  final idx = value.toInt();
                  if (idx >= 0 && idx < 7) {
                    return Padding(
                      padding: const EdgeInsets.only(top: 8.0),
                      child: Text(
                        dayLabels[idx],
                        style: const TextStyle(
                          color: AppTheme.textSecondary,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    );
                  }
                  return const SizedBox.shrink();
                },
              ),
            ),
            leftTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
          ),
          gridData: const FlGridData(show: false),
          borderData: FlBorderData(show: false),
          barGroups: List.generate(7, (i) {
            final weekday = i + 1;
            final data = weeklyData[weekday]!;
            final avg =
                data.isEmpty ? 0.0 : data.reduce((a, b) => a + b) / data.length;
            return BarChartGroupData(
              x: i,
              barRods: [
                BarChartRodData(
                  toY: avg,
                  color: color,
                  width: 20,
                  borderRadius: BorderRadius.circular(6),
                ),
              ],
            );
          }),
        ),
      ),
    );
  }

  /// Summary card calculated from actual analytics data
  Widget _buildSummaryCard(AnalyticsSummary summary) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          _buildSummaryRow(
            Icons.compress_rounded,
            "Avg Pressure",
            '${summary.avgPressure.toStringAsFixed(1)} g/cm²',
          ),
          const Divider(height: 24),
          _buildSummaryRow(
            Icons.thermostat_rounded,
            "Avg Temperature",
            summary.avgTemperature > 0
                ? '${summary.avgTemperature.toStringAsFixed(1)} °C'
                : 'N/A',
          ),
          const Divider(height: 24),
          _buildSummaryRow(
            Icons.trending_up_rounded,
            "Peak Pressure",
            '${summary.peakPressure.toStringAsFixed(1)} g/cm²',
          ),
          const Divider(height: 24),
          _buildSummaryRow(
            Icons.thermostat_auto_rounded,
            "Temp Range",
            summary.avgTemperature > 0
                ? '${summary.minTemperature.toStringAsFixed(1)}–${summary.maxTemperature.toStringAsFixed(1)} °C'
                : 'N/A',
          ),
          const Divider(height: 24),
          _buildSummaryRow(
            Icons.data_usage_rounded,
            "Total Readings",
            '${summary.totalReadings}',
          ),
          const Divider(height: 24),
          _buildSummaryRow(
            Icons.schedule_rounded,
            "Time Span",
            summary.timeSpan,
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryRow(IconData icon, String label, String value) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, color: AppTheme.primaryBlue, size: 22),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  color: AppTheme.textSecondary,
                  fontSize: 14,
                ),
              ),
              Text(
                value,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
