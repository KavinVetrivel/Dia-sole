import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'analytics_provider.dart';

class PdfExportResult {
  final String displayPath;
  final String uri;

  const PdfExportResult({required this.displayPath, required this.uri});
}

class PdfExportService {
  PdfExportService._();

  static const MethodChannel _storageChannel = MethodChannel(
    'com.diasole.diasole/storage',
  );

  static const List<String> _monthLabels = [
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

  static const List<String> _dayLabels = [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  /// Generates a PDF report from the current Analytics data and saves it to the device.
  static Future<PdfExportResult> exportAnalyticsPdf({
    required List<LogEntry> entries,
    required AnalyticsSummary summary,
    required String userName,
    required String userEmail,
  }) async {
    final doc = pw.Document();
    final now = DateTime.now();

    // Compute Monthly Pressure & Temperature Anomalies
    final Map<int, double> monthlyPressureAnomalies = {};
    final Map<int, double> monthlyTempAnomalies = {};
    final Map<int, List<double>> weeklyPressure = {
      1: [],
      2: [],
      3: [],
      4: [],
      5: [],
      6: [],
      7: [],
    };
    final Map<int, List<double>> weeklyTemp = {
      1: [],
      2: [],
      3: [],
      4: [],
      5: [],
      6: [],
      7: [],
    };

    for (final entry in entries) {
      final month = entry.timestamp.month;
      final pAnom = entry.maxPressureAnomaly;
      if (pAnom != null) {
        final capped = pAnom > 100.0 ? 100.0 : pAnom;
        if (!monthlyPressureAnomalies.containsKey(month) ||
            capped > monthlyPressureAnomalies[month]!) {
          monthlyPressureAnomalies[month] = capped;
        }
      }

      final tAnom = entry.maxTempAnomaly;
      if (tAnom != null) {
        final capped = tAnom > 42.0 ? 42.0 : tAnom;
        if (!monthlyTempAnomalies.containsKey(month) ||
            capped > monthlyTempAnomalies[month]!) {
          monthlyTempAnomalies[month] = capped;
        }
      }

      final avgP = entry.avgPressure;
      if (avgP > 0) {
        weeklyPressure[entry.timestamp.weekday]!.add(avgP > 100 ? 100 : avgP);
      }
      final avgT = entry.avgTemperature;
      if (avgT > 0) {
        weeklyTemp[entry.timestamp.weekday]!.add(avgT > 42 ? 42 : avgT);
      }
    }

    // Recent readings (cap at latest 100 rows to keep PDF fast & readable)
    final recentEntries = entries.length > 100
        ? entries.sublist(entries.length - 100).reversed.toList()
        : entries.reversed.toList();

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (pw.Context context) => [
          // Header
          pw.Container(
            padding: const pw.EdgeInsets.all(16),
            decoration: pw.BoxDecoration(
              color: PdfColor.fromHex('#2F6BFF'),
              borderRadius: pw.BorderRadius.circular(8),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'DiaSole Analytics Report',
                      style: pw.TextStyle(
                        color: PdfColors.white,
                        fontSize: 20,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text(
                      'Patient: $userName ($userEmail)',
                      style: const pw.TextStyle(
                        color: PdfColors.white,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
                pw.Text(
                  'Generated:\n${_formatDateTime(now)}',
                  textAlign: pw.TextAlign.right,
                  style: const pw.TextStyle(
                    color: PdfColors.white,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 20),

          // Summary Table
          pw.Text(
            'Data Summary',
            style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 8),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
              fontSize: 11,
            ),
            headerDecoration: pw.BoxDecoration(
              color: PdfColor.fromHex('#0F172A'),
            ),
            cellStyle: const pw.TextStyle(fontSize: 11),
            cellPadding: const pw.EdgeInsets.all(8),
            headers: ['Metric', 'Value'],
            data: [
              [
                'Average Pressure',
                '${summary.avgPressure.toStringAsFixed(1)} g/cm²',
              ],
              [
                'Average Temperature',
                summary.avgTemperature > 0
                    ? '${summary.avgTemperature.toStringAsFixed(1)} °C'
                    : 'N/A',
              ],
              [
                'Peak Pressure',
                '${summary.peakPressure.toStringAsFixed(1)} g/cm²',
              ],
              [
                'Temperature Range',
                summary.avgTemperature > 0
                    ? '${summary.minTemperature.toStringAsFixed(1)} - ${summary.maxTemperature.toStringAsFixed(1)} °C'
                    : 'N/A',
              ],
              ['Total Readings', '${summary.totalReadings}'],
              ['Time Span', summary.timeSpan],
            ],
          ),
          pw.SizedBox(height: 20),

          // Weekly Averages
          pw.Text(
            'Weekly Average Pressure & Temperature',
            style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 8),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
              fontSize: 10,
            ),
            headerDecoration: pw.BoxDecoration(
              color: PdfColor.fromHex('#2F6BFF'),
            ),
            cellStyle: const pw.TextStyle(fontSize: 10),
            cellPadding: const pw.EdgeInsets.all(6),
            headers: ['Day', 'Avg Pressure (g/cm²)', 'Avg Temperature (°C)'],
            data: List.generate(7, (i) {
              final day = i + 1;
              final pList = weeklyPressure[day]!;
              final tList = weeklyTemp[day]!;
              final pAvg = pList.isEmpty
                  ? '0.0'
                  : (pList.reduce((a, b) => a + b) / pList.length)
                      .toStringAsFixed(1);
              final tAvg = tList.isEmpty
                  ? 'N/A'
                  : (tList.reduce((a, b) => a + b) / tList.length)
                      .toStringAsFixed(1);
              return [_dayLabels[i], pAvg, tAvg];
            }),
          ),
          pw.SizedBox(height: 20),

          // Monthly Anomalies
          pw.Text(
            'Monthly Anomalies Summary',
            style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 8),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
              fontSize: 10,
            ),
            headerDecoration: pw.BoxDecoration(
              color: PdfColor.fromHex('#0F172A'),
            ),
            cellStyle: const pw.TextStyle(fontSize: 10),
            cellPadding: const pw.EdgeInsets.all(6),
            headers: [
              'Month',
              'Peak Pressure Anomaly (>= 70 g/cm²)',
              'Peak Temp Anomaly (> 2 °C diff)',
            ],
            data: List.generate(12, (i) {
              final m = i + 1;
              final pAnom = monthlyPressureAnomalies[m];
              final tAnom = monthlyTempAnomalies[m];
              return [
                _monthLabels[i],
                pAnom != null ? '${pAnom.toStringAsFixed(1)} g/cm²' : 'None',
                tAnom != null ? '${tAnom.toStringAsFixed(1)} °C' : 'None',
              ];
            }),
          ),
          pw.SizedBox(height: 20),

          // Recent Readings
          pw.Text(
            entries.length > 100
                ? 'Sensor Readings Log (Latest 100 of ${entries.length})'
                : 'Sensor Readings Log (${entries.length})',
            style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 8),
          if (recentEntries.isEmpty)
            pw.Text(
              'No analytics readings available.',
              style: const pw.TextStyle(fontSize: 11, color: PdfColors.grey700),
            )
          else
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
                fontSize: 9,
              ),
              headerDecoration: pw.BoxDecoration(
                color: PdfColor.fromHex('#2F6BFF'),
              ),
              cellStyle: const pw.TextStyle(fontSize: 9),
              cellPadding: const pw.EdgeInsets.all(5),
              headers: [
                'Timestamp',
                'Avg Pressure (g/cm²)',
                'Avg Temp (°C)',
                'Pressure Anomaly',
                'Temp Anomaly',
              ],
              data: recentEntries.map((e) {
                return [
                  _formatDateTime(e.timestamp),
                  e.avgPressure.toStringAsFixed(1),
                  e.avgTemperature > 0
                      ? e.avgTemperature.toStringAsFixed(1)
                      : 'N/A',
                  e.maxPressureAnomaly != null
                      ? '${e.maxPressureAnomaly!.toStringAsFixed(1)} g/cm²'
                      : 'Normal',
                  e.maxTempAnomaly != null
                      ? '${e.maxTempAnomaly!.toStringAsFixed(1)} °C'
                      : 'Normal',
                ];
              }).toList(),
            ),
        ],
      ),
    );

    final bytes = await doc.save();
    final fileName =
        'DiaSole_Analytics_${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}.pdf';

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final result = await _storageChannel.invokeMapMethod<String, dynamic>(
        'savePdfToDownloads',
        {'fileName': fileName, 'bytes': Uint8List.fromList(bytes)},
      );
      if (result != null) {
        return PdfExportResult(
          displayPath: result['displayPath'] as String? ?? 'Downloads/$fileName',
          uri: result['uri'] as String? ?? '',
        );
      }
    }

    // Fallback for non-Android platforms
    final dir =
        await getDownloadsDirectory() ??
        await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/$fileName');
    await file.writeAsBytes(bytes, flush: true);
    return PdfExportResult(displayPath: file.path, uri: file.uri.toString());
  }

  static Future<bool> openPdf(String uri) async {
    if (uri.isEmpty) return false;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final opened = await _storageChannel.invokeMethod<bool>('openPdf', {
          'uri': uri,
        });
        return opened ?? false;
      } catch (_) {
        return false;
      }
    }
    return false;
  }

  static String _formatDateTime(DateTime dt) {
    final y = dt.year.toString();
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm';
  }
}
