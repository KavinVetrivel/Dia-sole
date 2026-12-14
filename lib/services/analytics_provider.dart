import 'dart:convert';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/sensor_reading.dart';
import 'sensor_reading_repository.dart';

/// Represents a single parsed analytics reading entry (from Firebase /logs or live SQLite snapshots).
class LogEntry {
  final DateTime timestamp;
  final Map<String, Map<String, double>> sideData; // side -> zone -> pressure/temp

  LogEntry({required this.timestamp, required this.sideData});

  double get avgPressure {
    double sum = 0;
    int count = 0;
    for (final zones in sideData.values) {
      for (final entry in zones.entries) {
        if (entry.key.endsWith('_pressure')) {
          sum += entry.value;
          count++;
        }
      }
    }
    return count > 0 ? sum / count : 0;
  }

  double get avgTemperature {
    double sum = 0;
    int count = 0;
    for (final zones in sideData.values) {
      for (final entry in zones.entries) {
        if (entry.key.endsWith('_temperature') && entry.value > 0) {
          sum += entry.value;
          count++;
        }
      }
    }
    return count > 0 ? sum / count : 0;
  }

  List<double> get pressureValues {
    final values = <double>[];
    for (final zones in sideData.values) {
      for (final entry in zones.entries) {
        if (entry.key.endsWith('_pressure')) {
          values.add(entry.value);
        }
      }
    }
    return values;
  }

  List<double> get validTemperatureValues {
    final values = <double>[];
    for (final zones in sideData.values) {
      for (final entry in zones.entries) {
        if (entry.key.endsWith('_temperature') && entry.value > 0) {
          values.add(entry.value);
        }
      }
    }
    return values;
  }

  /// Pressure anomaly is >= 70.0 kPa.
  double? get maxPressureAnomaly {
    double maxVal = -1;
    for (final zones in sideData.values) {
      for (final entry in zones.entries) {
        if (entry.key.endsWith('_pressure') && entry.value >= 70.0) {
          if (entry.value > maxVal) maxVal = entry.value;
        }
      }
    }
    return maxVal != -1 ? maxVal : null;
  }

  /// Temperature anomaly is defined as a difference > 2.0 °C between corresponding zones.
  double? get maxTempAnomaly {
    double maxVal = -1;
    final leftZones = sideData['left'];
    final rightZones = sideData['right'];

    if (leftZones != null && rightZones != null) {
      for (final key in rightZones.keys) {
        if (!key.endsWith('_temperature')) continue;
        final rt = rightZones[key];
        final lt = leftZones[key];
        if (rt != null && lt != null && rt > 0 && lt > 0 && (lt - rt).abs() > 2.0) {
          final m = lt > rt ? lt : rt;
          if (m > maxVal) maxVal = m;
        }
      }
    }

    final zones = rightZones ?? leftZones ?? {};
    final pairs = [
      ['heel', 'oppositeHeel'],
      ['ball', 'oppositeBall'],
      ['toe', 'oppositeToe'],
    ];
    for (final pair in pairs) {
      final t1 = zones['${pair[0]}_temperature'];
      final t2 = zones['${pair[1]}_temperature'];
      if (t1 != null && t2 != null && t1 > 0 && t2 > 0) {
        if ((t1 - t2).abs() > 2.0) {
          final m = t1 > t2 ? t1 : t2;
          if (m > maxVal) maxVal = m;
        }
      }
    }
    return maxVal != -1 ? maxVal : null;
  }
}

class AnalyticsSummary {
  final double avgPressure;
  final double avgTemperature;
  final double peakPressure;
  final double minTemperature;
  final double maxTemperature;
  final int totalReadings;
  final String timeSpan;

  const AnalyticsSummary({
    required this.avgPressure,
    required this.avgTemperature,
    required this.peakPressure,
    required this.minTemperature,
    required this.maxTemperature,
    required this.totalReadings,
    required this.timeSpan,
  });

  factory AnalyticsSummary.fromEntries(
    List<LogEntry> entries, {
    DateTime? now,
  }) {
    double pressureSum = 0;
    int pressureCount = 0;
    double maxPressure = 0;

    double tempSum = 0;
    int tempCount = 0;
    double minTemp = double.infinity;
    double maxTemp = 0;

    DateTime? oldestTimestamp;

    for (final entry in entries) {
      if (oldestTimestamp == null || entry.timestamp.isBefore(oldestTimestamp)) {
        oldestTimestamp = entry.timestamp;
      }

      for (final p in entry.pressureValues) {
        pressureSum += p;
        pressureCount++;
        if (p > maxPressure) maxPressure = p;
      }

      for (final t in entry.validTemperatureValues) {
        tempSum += t;
        tempCount++;
        if (t < minTemp) minTemp = t;
        if (t > maxTemp) maxTemp = t;
      }
    }

    final double totalAvgPressure =
        pressureCount > 0 ? pressureSum / pressureCount : 0.0;
    final double totalAvgTemp = tempCount > 0 ? tempSum / tempCount : 0.0;
    if (minTemp == double.infinity) minTemp = 0.0;

    String timeRange = 'N/A';
    if (oldestTimestamp != null) {
      final current = now ?? DateTime.now();
      final todayDate = DateTime(current.year, current.month, current.day);
      final oldestDate = DateTime(
        oldestTimestamp.year,
        oldestTimestamp.month,
        oldestTimestamp.day,
      );
      final days = todayDate.difference(oldestDate).inDays;
      final safeDays = days < 0 ? 0 : days;
      timeRange = safeDays == 1 ? '1 day' : '$safeDays days';
    }

    return AnalyticsSummary(
      avgPressure: totalAvgPressure,
      avgTemperature: totalAvgTemp,
      peakPressure: maxPressure,
      minTemperature: minTemp,
      maxTemperature: maxTemp,
      totalReadings: entries.length,
      timeSpan: timeRange,
    );
  }
}

class AnalyticsProvider extends ChangeNotifier {
  static const String _clearedAtKey = 'analytics_history_cleared_at';
  static const String _clearedKeysKey = 'analytics_cleared_unparsed_keys';
  static const String _clearedListLenKey = 'analytics_cleared_list_len';

  final DatabaseReference _dbRef = FirebaseDatabase.instance.ref();
  final SensorReadingRepository _repository = SensorReadingRepository();

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  bool _hasLoaded = false;
  bool get hasLoaded => _hasLoaded;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  List<LogEntry> _logEntries = [];
  List<LogEntry> get logEntries => List.unmodifiable(_logEntries);

  DateTime? _historyClearedAt;
  Set<String> _clearedUnparsedKeys = {};
  int _clearedListLength = 0;

  // Keep track of unparsed keys seen in the most recent /logs snapshot so Clear History
  // can mark them cleared even if they lack timestamps.
  final Set<String> _currentUnparsedKeys = {};
  int _currentListLength = 0;

  AnalyticsProvider() {
    _loadClearMarkers();
  }

  Future<void> _loadClearMarkers() async {
    final prefs = await SharedPreferences.getInstance();
    final clearedStr = prefs.getString(_clearedAtKey);
    if (clearedStr != null) {
      _historyClearedAt = DateTime.tryParse(clearedStr);
    }
    final keysStr = prefs.getString(_clearedKeysKey);
    if (keysStr != null) {
      try {
        _clearedUnparsedKeys = Set<String>.from(jsonDecode(keysStr) as List);
      } catch (_) {}
    }
    _clearedListLength = prefs.getInt(_clearedListLenKey) ?? 0;
  }

  Future<void> markHistoryCleared() async {
    final now = DateTime.now();
    _historyClearedAt = now;
    _clearedUnparsedKeys.addAll(_currentUnparsedKeys);
    _clearedListLength = _currentListLength;
    _logEntries = [];

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_clearedAtKey, now.toIso8601String());
    await prefs.setString(
      _clearedKeysKey,
      jsonEncode(_clearedUnparsedKeys.toList()),
    );
    await prefs.setInt(_clearedListLenKey, _clearedListLength);
    notifyListeners();
  }

  Future<void> fetchHistoricalData() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _loadClearMarkers();

      final String timestamp = DateTime.now().toIso8601String();
      print('');
      print('┌──────────────────────────────────────────────────────────────');
      print('│ [DiaSole] ANALYTICS — FETCHING HISTORICAL DATA');
      print('│ Timestamp : $timestamp');
      print('│ Node      : /logs');
      print('├──────────────────────────────────────────────────────────────');

      final snapshot = await _dbRef.child('logs').get();
      final entries = <LogEntry>[];
      _currentUnparsedKeys.clear();
      _currentListLength = 0;

      const zones = [
        'heel',
        'ball',
        'toe',
        'oppositeHeel',
        'oppositeBall',
        'oppositeToe',
      ];

      if (snapshot.exists && snapshot.value != null) {
        final rawData = snapshot.value;

        if (rawData is Map) {
          final logsMap = Map<String, dynamic>.from(rawData);
          print('│ Status    : ✅ ${logsMap.length} log entries found');

          for (final key in logsMap.keys) {
            final entryData = logsMap[key];
            if (entryData is! Map) continue;
            final entryMap = Map<String, dynamic>.from(entryData);

            DateTime? parsedTimestamp = _extractTimestamp(entryMap, fallbackKey: key);

            if (parsedTimestamp == null) {
              _currentUnparsedKeys.add(key);
              if (_clearedUnparsedKeys.contains(key)) {
                continue;
              }
            } else if (_historyClearedAt != null &&
                !parsedTimestamp.isAfter(_historyClearedAt!)) {
              continue;
            }

            final entryTimestamp = parsedTimestamp ?? DateTime.now();
            final zoneValues = _parseZoneValues(entryMap, zones);

            if (zoneValues.isNotEmpty) {
              entries.add(
                LogEntry(
                  timestamp: entryTimestamp,
                  sideData: {'right': zoneValues},
                ),
              );
            }
          }
        } else if (rawData is List) {
          _currentListLength = rawData.length;
          print('│ Status    : ✅ ${rawData.length} log entries found (list format)');
          for (int i = 0; i < rawData.length; i++) {
            final item = rawData[i];
            if (item == null || item is! Map) continue;
            final entryMap = Map<String, dynamic>.from(item);

            DateTime? parsedTimestamp = _extractTimestamp(entryMap);

            if (parsedTimestamp == null) {
              if (i < _clearedListLength) continue;
            } else if (_historyClearedAt != null &&
                !parsedTimestamp.isAfter(_historyClearedAt!)) {
              continue;
            }

            final entryTimestamp =
                parsedTimestamp ??
                DateTime.now().subtract(Duration(hours: rawData.length - i));
            final zoneValues = _parseZoneValues(entryMap, zones);

            if (zoneValues.isNotEmpty) {
              entries.add(
                LogEntry(
                  timestamp: entryTimestamp,
                  sideData: {'right': zoneValues},
                ),
              );
            }
          }
        }
      } else {
        print('│ Status    : ⚠️  No data at /logs');
      }

      // Include any fresh local SQLite readings captured after history was cleared
      // (so "Clear history" immediately updates the app with the latest /live readings).
      if (_historyClearedAt != null) {
        final localRows = await _repository.exportReadingsAsJson(
          startTime: _historyClearedAt,
        );
        if (localRows.isNotEmpty) {
          final Map<String, Map<String, Map<String, double>>> grouped = {};
          for (final row in localRows) {
            final tsStr = row['timestamp'] as String;
            final side = row['side'] as String;
            final zoneEnum = row['zone'] as String;
            final idx = SensorZone.values.indexWhere((z) => z.name == zoneEnum);
            if (idx < 0 || idx >= zones.length) continue;
            final zoneName = zones[idx];

            final sideMap = grouped
                .putIfAbsent(tsStr, () => {})
                .putIfAbsent(side, () => {});
            sideMap['${zoneName}_pressure'] =
                (row['pressure'] as num).toDouble();
            final temp = (row['temperature'] as num).toDouble();
            if (temp > 0) {
              sideMap['${zoneName}_temperature'] = temp;
            }
          }

          for (final entry in grouped.entries) {
            final ts = DateTime.tryParse(entry.key) ?? DateTime.now();
            entries.add(LogEntry(timestamp: ts, sideData: entry.value));
          }
        }
      }

      entries.sort((a, b) => a.timestamp.compareTo(b.timestamp));
      print('│ Parsed    : ${entries.length} valid entries');
      print('└──────────────────────────────────────────────────────────────');
      print('');

      _logEntries = entries;
      _hasLoaded = true;
      _isLoading = false;
      notifyListeners();
    } catch (e, stack) {
      print('│ Status    : ❌ ERROR');
      print('│ Error     : $e');
      print('│ Stack     : $stack');
      print('└──────────────────────────────────────────────────────────────');
      print('');
      _errorMessage = e.toString();
      _isLoading = false;
      notifyListeners();
    }
  }

  DateTime? _extractTimestamp(
    Map<String, dynamic> entryMap, {
    String? fallbackKey,
  }) {
    for (final field in ['timestamp', 'ts', 'time', 'date', 'created_at', 'createdAt']) {
      if (entryMap.containsKey(field)) {
        final parsed = _tryParseTimestamp(entryMap[field]);
        if (parsed != null) return parsed;
      }
    }
    if (fallbackKey != null) {
      return _tryParseTimestamp(fallbackKey);
    }
    return null;
  }

  DateTime? _tryParseTimestamp(dynamic raw) {
    if (raw == null) return null;
    if (raw is int) {
      return _epochToDateTime(raw);
    }
    if (raw is num) {
      return _epochToDateTime(raw.toInt());
    }
    final str = raw.toString().trim();
    if (str.isEmpty) return null;
    final asInt = int.tryParse(str);
    if (asInt != null) {
      return _epochToDateTime(asInt);
    }
    return DateTime.tryParse(str);
  }

  DateTime? _epochToDateTime(int value) {
    // 13+ digits -> milliseconds, 10 digits -> seconds
    if (value >= 1000000000000) {
      return DateTime.fromMillisecondsSinceEpoch(value);
    }
    if (value >= 1000000000) {
      return DateTime.fromMillisecondsSinceEpoch(value * 1000);
    }
    return null;
  }

  Map<String, double> _parseZoneValues(
    Map<String, dynamic> entryMap,
    List<String> zones,
  ) {
    final zoneValues = <String, double>{};
    for (int i = 0; i < 6; i++) {
      final pKey = 'p${i + 1}';
      final tKey = 't${i + 1}';
      final zone = zones[i];

      if (entryMap.containsKey(pKey)) {
        final p = entryMap[pKey];
        zoneValues['${zone}_pressure'] =
            (p is num) ? p.toDouble() : (double.tryParse(p.toString()) ?? 0.0);
      }
      if (entryMap.containsKey(tKey)) {
        final t = entryMap[tKey];
        zoneValues['${zone}_temperature'] =
            (t is num) ? t.toDouble() : (double.tryParse(t.toString()) ?? 0.0);
      }
    }
    return zoneValues;
  }

  AnalyticsSummary computeSummary({DateTime? now}) {
    return AnalyticsSummary.fromEntries(_logEntries, now: now);
  }
}
