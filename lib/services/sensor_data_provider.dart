import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/anomaly_notification.dart';
import '../models/sensor_reading.dart';
import 'ble_types.dart';
import 'notification_service.dart';
import 'sensor_reading_repository.dart';

class TemperatureAsymmetryAlert {
  final String side;
  final String zone;
  final double difference;
  final int zoneIndex;
  final double leftTemp;
  final double rightTemp;

  TemperatureAsymmetryAlert(
    this.side,
    this.zone,
    this.difference, {
    this.zoneIndex = 0,
    this.leftTemp = 0.0,
    this.rightTemp = 0.0,
  });
}

class HighPressureAlert {
  final DeviceSide side;
  final List<SensorZone> affectedZones;
  HighPressureAlert(this.side, this.affectedZones);
}

class SensorDataProvider extends ChangeNotifier {
  static const String _tag = '[SensorDataProvider]';
  static const String _pushPrefsKey = 'push_notifications_enabled';
  static const String _notificationsPrefsKey = 'anomaly_notifications_v1';
  static const double temperatureAnomalyThreshold = 2.0;

  static const List<String> _zoneNames = [
    'S1 (Inner Toe)',
    'S2 (Inner Ball)',
    'S3 (Middle Ball)',
    'S4 (Outer Ball)',
    'S5 (Midfoot)',
    'S6 (Heel)',
  ];

  final SensorReadingRepository _repository = SensorReadingRepository();
  final DatabaseReference _dbRef = FirebaseDatabase.instance.ref();

  /// Real-time stream subscription for /live node
  StreamSubscription<DatabaseEvent>? _liveSubscription;

  final Map<DeviceSide, Map<SensorZone, SensorReading?>> _latestReadings = {
    DeviceSide.left: {
      SensorZone.s1: null,
      SensorZone.s2: null,
      SensorZone.s3: null,
      SensorZone.s4: null,
      SensorZone.s5: null,
      SensorZone.s6: null,
    },
    DeviceSide.right: {
      SensorZone.s1: null,
      SensorZone.s2: null,
      SensorZone.s3: null,
      SensorZone.s4: null,
      SensorZone.s5: null,
      SensorZone.s6: null,
    },
  };

  final Map<DeviceSide, BleConnectionStatus> _connectionStatus = {
    DeviceSide.left: BleConnectionStatus.connected,
    DeviceSide.right: BleConnectionStatus.connected,
  };

  final Map<DeviceSide, DateTime?> _lastUpdateTime = {
    DeviceSide.left: null,
    DeviceSide.right: null,
  };

  DateTime? lastSyncTime;

  bool _pushNotificationsEnabled = true;
  bool get pushNotificationsEnabled => _pushNotificationsEnabled;

  List<AnomalyNotification> _anomalyNotifications = [];
  List<AnomalyNotification> get anomalyNotifications =>
      List.unmodifiable(_anomalyNotifications);

  final Map<int, double> _activeAnomalyDiffs = {};
  final Map<int, DateTime> _lastZoneNotificationTime = {};
  bool _prefsLoaded = false;

  SensorDataProvider() {
    final String initTimestamp = DateTime.now().toIso8601String();
    print('');
    print('╔══════════════════════════════════════════════════════════════╗');
    print('║  [DiaSole] SensorDataProvider initialized                   ║');
    print('║  Timestamp: $initTimestamp');
    print('║  Firebase RTDB: /live (real-time stream)                     ║');
    print('╚══════════════════════════════════════════════════════════════╝');
    print('');
    _initPreferencesAndNotifications();
    _startLiveStream();
  }

  Future<void> _initPreferencesAndNotifications() async {
    await NotificationService.instance.init();
    final prefs = await SharedPreferences.getInstance();
    _pushNotificationsEnabled = prefs.getBool(_pushPrefsKey) ?? true;

    final rawList = prefs.getString(_notificationsPrefsKey);
    if (rawList != null && rawList.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawList) as List<dynamic>;
        _anomalyNotifications = decoded
            .map(
              (item) =>
                  AnomalyNotification.fromJson(Map<String, dynamic>.from(item)),
            )
            .toList();
      } catch (e) {
        if (kDebugMode) print('$_tag Error loading notifications: $e');
      }
    }

    _prefsLoaded = true;
    if (_pushNotificationsEnabled) {
      await NotificationService.instance.requestPermission();
    }

    // Evaluate any readings that arrived before preferences finished loading
    _evaluateTemperatureAnomalies(DateTime.now());
    notifyListeners();
  }

  Future<void> _saveNotifications() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(
      _anomalyNotifications.map((n) => n.toJson()).toList(),
    );
    await prefs.setString(_notificationsPrefsKey, encoded);
  }

  /// Enable or disable real-time push notifications for temperature anomalies.
  Future<bool> setPushNotificationsEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();

    if (enabled) {
      final granted = await NotificationService.instance.requestPermission();
      if (!granted) {
        _pushNotificationsEnabled = false;
        await prefs.setBool(_pushPrefsKey, false);
        notifyListeners();
        return false;
      }

      _pushNotificationsEnabled = true;
      await prefs.setBool(_pushPrefsKey, true);
      notifyListeners();

      // Immediately push a notification if there is currently an active anomaly
      final activeAlerts = getTemperatureAsymmetryAlerts();
      for (final alert in activeAlerts) {
        await _pushSystemAlert(alert);
      }
      return true;
    } else {
      _pushNotificationsEnabled = false;
      await prefs.setBool(_pushPrefsKey, false);
      await NotificationService.instance.cancelAll();
      notifyListeners();
      return true;
    }
  }

  Future<void> _pushSystemAlert(TemperatureAsymmetryAlert alert) async {
    await NotificationService.instance.showTemperatureAnomalyNotification(
      id: 1000 + alert.zoneIndex,
      title: 'Temperature Anomaly: ${alert.zone}',
      body:
          '${alert.difference.toStringAsFixed(1)} °C difference between feet '
          '(${alert.leftTemp.toStringAsFixed(1)} °C vs ${alert.rightTemp.toStringAsFixed(1)} °C). '
          '${alert.side} foot is warmer.',
    );
  }

  /// Start a real-time listener on the Firebase /live node.
  /// Uses onValue to receive every data change instantly.
  void _startLiveStream() {
    _liveSubscription?.cancel();

    final String startTimestamp = DateTime.now().toIso8601String();
    print('┌──────────────────────────────────────────────────────────────');
    print('│ [DiaSole] FIREBASE LIVE STREAM');
    print('│ Timestamp : $startTimestamp');
    print('│ Node      : /live');
    print('│ Method    : onValue (real-time listener)');
    print('└──────────────────────────────────────────────────────────────');
    print('');

    _liveSubscription = _dbRef.child('live').onValue.listen(
      (DatabaseEvent event) {
        final DateTime now = DateTime.now();
        final String timestamp = now.toIso8601String();

        if (event.snapshot.exists && event.snapshot.value != null) {
          final rawVal = event.snapshot.value;
          if (rawVal is! Map) return;
          final data = Map<String, dynamic>.from(rawVal);
          print('');
          print('┌──────────────────────────────────────────────────────────────');
          print('│ [DiaSole] LIVE DATA RECEIVED');
          print('│ Timestamp : $timestamp');
          print('│ Node      : /live');
          print('├──────────────────────────────────────────────────────────────');
          print('│ Status    : ✅ Data received');
          _logFirebaseData(data, timestamp);
          _processCloudData(data, timestamp: now);
          lastSyncTime = now;
          notifyListeners();
          print('└──────────────────────────────────────────────────────────────');
          print('');
        } else {
          print('');
          print('┌──────────────────────────────────────────────────────────────');
          print('│ [DiaSole] LIVE DATA EVENT');
          print('│ Timestamp : $timestamp');
          print('│ Status    : ⚠️  No data at /live (snapshot empty)');
          print('└──────────────────────────────────────────────────────────────');
          print('');
        }
      },
      onError: (error) {
        final String timestamp = DateTime.now().toIso8601String();
        print('');
        print('┌──────────────────────────────────────────────────────────────');
        print('│ [DiaSole] LIVE STREAM ERROR');
        print('│ Timestamp : $timestamp');
        print('│ Error     : $error');
        print('└──────────────────────────────────────────────────────────────');
        print('');
      },
    );
  }

  /// Fetch the most recent /live snapshot on demand (e.g. after clearing history).
  Future<void> refreshLatestFromCloud() async {
    try {
      final snapshot = await _dbRef.child('live').get();
      if (snapshot.exists && snapshot.value != null && snapshot.value is Map) {
        final now = DateTime.now();
        final data = Map<String, dynamic>.from(snapshot.value as Map);
        _processCloudData(data, timestamp: now);
        lastSyncTime = now;
        notifyListeners();
      }
    } catch (e) {
      if (kDebugMode) print('$_tag refreshLatestFromCloud error: $e');
    }
  }

  /// Logs all fetched Firebase data in a structured, readable format to the terminal.
  void _logFirebaseData(Map<String, dynamic> data, String timestamp) {
    print('│');
    print('│ ┌────────────────┬────────────┬──────────────┐');
    print('│ │ Sensor         │ Value      │ Type         │');
    print('│ ├────────────────┼────────────┼──────────────┤');
    int totalReadings = 0;
    for (int i = 1; i <= 6; i++) {
      if (data.containsKey('p$i')) {
        final pVal = data['p$i'];
        final p = pVal is num
            ? pVal.toDouble()
            : double.tryParse(pVal.toString()) ?? 0.0;
        print(
          '│ │ p$i             │ ${p.toStringAsFixed(2).padRight(10)} │ Pressure     │',
        );
        totalReadings++;
      }
    }
    for (int i = 1; i <= 5; i++) {
      if (data.containsKey('t$i')) {
        final tVal = data['t$i'];
        final t = tVal is num
            ? tVal.toDouble()
            : double.tryParse(tVal.toString()) ?? 0.0;
        print(
          '│ │ t$i             │ ${t.toStringAsFixed(2).padRight(10)} │ Temperature  │',
        );
        totalReadings++;
      }
    }
    print('│ └────────────────┴────────────┴──────────────┘');
    print('│');
    print('│ 📊 Total sensor readings fetched: $totalReadings');
    print('│ 🕐 Fetch timestamp: $timestamp');
  }

  double _parseDouble(dynamic val) {
    if (val == null) return 0.0;
    if (val is num) return val.toDouble();
    return double.tryParse(val.toString()) ?? 0.0;
  }

  void _processSideMap(
    Map<String, dynamic> sideMap,
    DeviceSide side,
    DateTime now, {
    String pPrefix = 'p',
    String tPrefix = 't',
  }) {
    final zones = SensorZone.values;
    for (int i = 0; i < 6; i++) {
      final pKey = '$pPrefix${i + 1}';
      String tKey = '';
      if (i < 4) {
        tKey = '$tPrefix${i + 1}';
      } else if (i == 5) {
        tKey = '${tPrefix}5';
      }

      final hasP = sideMap.containsKey(pKey);
      final hasT = tKey.isNotEmpty && sideMap.containsKey(tKey);

      if (hasP || hasT) {
        final p = _parseDouble(sideMap[pKey]);
        final t = hasT ? _parseDouble(sideMap[tKey]) : 0.0;

        final reading = SensorReading(
          side: side,
          zone: zones[i],
          pressure: p,
          temperature: t,
          timestamp: now,
        );

        _latestReadings[side]![zones[i]] = reading;
        _repository.insertReading(reading);
      }
    }
    _lastUpdateTime[side] = now;
  }

  void _processCloudData(Map<String, dynamic> data, {DateTime? timestamp}) {
    bool hasUpdates = false;
    final now = timestamp ?? DateTime.now();

    // Case 1: Nested left/right maps in Firebase /live
    if (data['left'] is Map || data['right'] is Map) {
      if (data['left'] is Map) {
        _processSideMap(
          Map<String, dynamic>.from(data['left'] as Map),
          DeviceSide.left,
          now,
        );
        hasUpdates = true;
      }
      if (data['right'] is Map) {
        _processSideMap(
          Map<String, dynamic>.from(data['right'] as Map),
          DeviceSide.right,
          now,
        );
        hasUpdates = true;
      }
    }
    // Case 2: Prefixed left/right keys (lp1/rp1, lt1/rt1 or left_p1/right_p1)
    else if (data.keys.any(
      (k) =>
          k.startsWith('lp') ||
          k.startsWith('lt') ||
          k.startsWith('rp') ||
          k.startsWith('rt') ||
          k.startsWith('left_') ||
          k.startsWith('right_'),
    )) {
      if (data.keys.any((k) => k.startsWith('lp') || k.startsWith('lt'))) {
        _processSideMap(data, DeviceSide.left, now, pPrefix: 'lp', tPrefix: 'lt');
        hasUpdates = true;
      } else if (data.keys.any((k) => k.startsWith('left_'))) {
        _processSideMap(
          data,
          DeviceSide.left,
          now,
          pPrefix: 'left_p',
          tPrefix: 'left_t',
        );
        hasUpdates = true;
      }
      if (data.keys.any((k) => k.startsWith('rp') || k.startsWith('rt'))) {
        _processSideMap(
          data,
          DeviceSide.right,
          now,
          pPrefix: 'rp',
          tPrefix: 'rt',
        );
        hasUpdates = true;
      } else if (data.keys.any((k) => k.startsWith('right_'))) {
        _processSideMap(
          data,
          DeviceSide.right,
          now,
          pPrefix: 'right_p',
          tPrefix: 'right_t',
        );
        hasUpdates = true;
      }
    }
    // Case 3: Flat single-foot keys (p1..p6, t1..t5)
    else {
      final zones = SensorZone.values;
      for (int i = 0; i < 6; i++) {
        final pKey = 'p${i + 1}';
        String tKey = '';
        if (i < 4) {
          tKey = 't${i + 1}';
        } else if (i == 5) {
          tKey = 't5';
        }

        final bool hasP = data.containsKey(pKey);
        final bool hasT = tKey.isNotEmpty && data.containsKey(tKey);

        if (hasP || hasT) {
          final p = _parseDouble(data[pKey]);
          final t = hasT ? _parseDouble(data[tKey]) : 0.0;

          final rightReading = SensorReading(
            side: DeviceSide.right,
            zone: zones[i],
            pressure: p,
            temperature: t,
            timestamp: now,
          );
          final leftReading = SensorReading(
            side: DeviceSide.left,
            zone: zones[i],
            pressure: p,
            temperature: t,
            timestamp: now,
          );

          _latestReadings[DeviceSide.right]![zones[i]] = rightReading;
          _latestReadings[DeviceSide.left]![zones[i]] = leftReading;
          _repository.insertReading(rightReading);
          hasUpdates = true;
        }
      }
      if (hasUpdates) {
        _lastUpdateTime[DeviceSide.right] = now;
        _lastUpdateTime[DeviceSide.left] = now;
      }
    }

    if (hasUpdates) {
      if (_prefsLoaded) {
        _evaluateTemperatureAnomalies(now);
      }
      notifyListeners();
    }
  }

  /// Checks whether any corresponding points between left and right feet have
  /// a temperature difference > 2.0 °C, records anomaly notifications, and
  /// triggers real-time local push notifications when enabled.
  void _evaluateTemperatureAnomalies(DateTime now) {
    final leftT = getTemperatures(DeviceSide.left);
    final rightT = getTemperatures(DeviceSide.right);
    if (leftT == null || rightT == null) return;

    bool listUpdated = false;

    for (int i = 0; i < 6; i++) {
      if (i == 4) continue; // S5 has no temperature sensor
      final lTemp = leftT[i];
      final rTemp = rightT[i];

      if (lTemp <= 0 || rTemp <= 0) {
        _activeAnomalyDiffs.remove(i);
        continue;
      }

      final diff = (lTemp - rTemp).abs();
      if (diff > temperatureAnomalyThreshold) {
        final prevDiff = _activeAnomalyDiffs[i];
        final lastNotified = _lastZoneNotificationTime[i];
        final cooldownElapsed =
            lastNotified == null ||
            now.difference(lastNotified).inMinutes >= 5;
        final significantSpike =
            prevDiff != null &&
            (diff - prevDiff).abs() >= 0.5 &&
            (lastNotified == null ||
                now.difference(lastNotified).inSeconds >= 30);

        if (prevDiff == null || cooldownElapsed || significantSpike) {
          _activeAnomalyDiffs[i] = diff;
          _lastZoneNotificationTime[i] = now;

          final highSide = lTemp > rTemp ? 'Left' : 'Right';
          final notification = AnomalyNotification(
            id: '${now.microsecondsSinceEpoch}_$i',
            zone: _zoneNames[i],
            highSide: highSide,
            leftTemp: lTemp,
            rightTemp: rTemp,
            difference: diff,
            timestamp: now,
          );

          _anomalyNotifications.insert(0, notification);
          if (_anomalyNotifications.length > 50) {
            _anomalyNotifications = _anomalyNotifications.sublist(0, 50);
          }
          listUpdated = true;

          if (_pushNotificationsEnabled) {
            _pushSystemAlert(
              TemperatureAsymmetryAlert(
                highSide,
                _zoneNames[i],
                diff,
                zoneIndex: i,
                leftTemp: lTemp,
                rightTemp: rTemp,
              ),
            );
          }
        }
      } else {
        _activeAnomalyDiffs.remove(i);
      }
    }

    if (listUpdated) {
      _saveNotifications();
    }
  }

  Future<void> clearAnomalyNotifications() async {
    _anomalyNotifications.clear();
    _activeAnomalyDiffs.clear();
    _lastZoneNotificationTime.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_notificationsPrefsKey);
    await NotificationService.instance.cancelAll();
    notifyListeners();
  }

  /// Clears all historical readings & anomaly notifications up to now,
  /// and fetches the latest reading from Firebase /live.
  Future<void> clearHistoryAndRefreshLatest() async {
    await _repository.deleteAllReadings();
    _anomalyNotifications.clear();
    _activeAnomalyDiffs.clear();
    _lastZoneNotificationTime.clear();

    for (final side in DeviceSide.values) {
      for (final zone in SensorZone.values) {
        _latestReadings[side]![zone] = null;
      }
      _lastUpdateTime[side] = null;
    }
    lastSyncTime = null;

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_notificationsPrefsKey);
    await NotificationService.instance.cancelAll();
    notifyListeners();

    await refreshLatestFromCloud();
  }

  List<double>? getPressures(DeviceSide side) {
    return [
      _latestReadings[side]?[SensorZone.s1]?.pressure ?? 0.0,
      _latestReadings[side]?[SensorZone.s2]?.pressure ?? 0.0,
      _latestReadings[side]?[SensorZone.s3]?.pressure ?? 0.0,
      _latestReadings[side]?[SensorZone.s4]?.pressure ?? 0.0,
      _latestReadings[side]?[SensorZone.s5]?.pressure ?? 0.0,
      _latestReadings[side]?[SensorZone.s6]?.pressure ?? 0.0,
    ];
  }

  List<double>? getTemperatures(DeviceSide side) {
    return [
      _latestReadings[side]?[SensorZone.s1]?.temperature ?? 0.0,
      _latestReadings[side]?[SensorZone.s2]?.temperature ?? 0.0,
      _latestReadings[side]?[SensorZone.s3]?.temperature ?? 0.0,
      _latestReadings[side]?[SensorZone.s4]?.temperature ?? 0.0,
      0.0, // s5 has no temperature
      _latestReadings[side]?[SensorZone.s6]?.temperature ?? 0.0,
    ];
  }

  /// Returns all corresponding foot zones where temperature difference > 2.0 °C.
  List<TemperatureAsymmetryAlert> getTemperatureAsymmetryAlerts() {
    final leftT = getTemperatures(DeviceSide.left);
    final rightT = getTemperatures(DeviceSide.right);
    if (leftT == null || rightT == null) return [];

    final alerts = <TemperatureAsymmetryAlert>[];
    for (int i = 0; i < 6; i++) {
      if (i == 4) continue; // S5 has no temperature
      if (leftT[i] <= 0 || rightT[i] <= 0) continue;
      final diff = (leftT[i] - rightT[i]).abs();
      if (diff > temperatureAnomalyThreshold) {
        final highSide = leftT[i] > rightT[i] ? 'Left' : 'Right';
        alerts.add(
          TemperatureAsymmetryAlert(
            highSide,
            _zoneNames[i],
            diff,
            zoneIndex: i,
            leftTemp: leftT[i],
            rightTemp: rightT[i],
          ),
        );
      }
    }
    return alerts;
  }

  TemperatureAsymmetryAlert? getTemperatureAsymmetryAlert() {
    final alerts = getTemperatureAsymmetryAlerts();
    if (alerts.isEmpty) return null;
    alerts.sort((a, b) => b.difference.compareTo(a.difference));
    return alerts.first;
  }

  HighPressureAlert? getHighPressureAlert({double threshold = 0.8}) {
    for (final side in [DeviceSide.left, DeviceSide.right]) {
      final p = getPressures(side);
      if (p == null) continue;
      final highZones = <SensorZone>[];
      if (p[0] > threshold) highZones.add(SensorZone.s1);
      if (p[1] > threshold) highZones.add(SensorZone.s2);
      if (p[2] > threshold) highZones.add(SensorZone.s3);
      if (p[3] > threshold) highZones.add(SensorZone.s4);
      if (p[4] > threshold) highZones.add(SensorZone.s5);
      if (p[5] > threshold) highZones.add(SensorZone.s6);
      if (highZones.isNotEmpty) return HighPressureAlert(side, highZones);
    }
    return null;
  }

  bool isConnected(DeviceSide side) => true;
  bool get hasAnyConnection => true;
  BleConnectionStatus getConnectionStatus(DeviceSide side) =>
      _connectionStatus[side]!;

  @override
  void dispose() {
    _liveSubscription?.cancel();
    _liveSubscription = null;
    print('[DiaSole] Live stream subscription cancelled.');
    super.dispose();
  }

  Future<List<BleScannedDevice>> scanForDevices() async => [];
  Future<void> connectToDevice(BluetoothDevice device, DeviceSide side) async {}
  Future<void> disconnectSide(DeviceSide side) async {}
}
