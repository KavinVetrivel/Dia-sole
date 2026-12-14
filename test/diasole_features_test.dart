import 'package:diasole/models/anomaly_notification.dart';
import 'package:diasole/services/analytics_provider.dart';
import 'package:diasole/widgets/bottom_nav_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AnomalyNotification', () {
    test('serializes and formats temperature asymmetry description', () {
      final ts = DateTime(2026, 12, 14, 20, 30);
      final notification = AnomalyNotification(
        id: '123_0',
        zone: 'S1 (Inner Toe)',
        highSide: 'Left',
        leftTemp: 36.8,
        rightTemp: 34.5,
        difference: 2.3,
        timestamp: ts,
      );

      final restored = AnomalyNotification.fromJson(notification.toJson());
      expect(restored.id, '123_0');
      expect(restored.zone, 'S1 (Inner Toe)');
      expect(restored.difference, 2.3);
      expect(restored.title, 'Temperature Anomaly: S1 (Inner Toe)');
      expect(restored.description, contains('2.3 °C'));
      expect(restored.description, contains('Left foot is warmer'));
    });
  });

  group('LogEntry temperature anomaly threshold (> 2.0 C)', () {
    test('returns null when corresponding point difference is <= 2.0', () {
      final entry = LogEntry(
        timestamp: DateTime(2026, 12, 14),
        sideData: {
          'left': {'heel_temperature': 34.0},
          'right': {'heel_temperature': 36.0},
        },
      );
      expect(entry.maxTempAnomaly, isNull);
    });

    test('returns peak temperature when corresponding point difference is > 2.0', () {
      final entry = LogEntry(
        timestamp: DateTime(2026, 12, 14),
        sideData: {
          'left': {'heel_temperature': 34.0},
          'right': {'heel_temperature': 36.1},
        },
      );
      expect(entry.maxTempAnomaly, 36.1);
    });
  });

  group('AnalyticsSummary.fromEntries', () {
    test('computes true sensor stats and days from today to oldest reading', () {
      final entries = [
        LogEntry(
          timestamp: DateTime(2026, 12, 12, 10, 0),
          sideData: {
            'right': {
              'heel_pressure': 80.0,
              'ball_pressure': 20.0,
              'heel_temperature': 36.5,
              'ball_temperature': 0.0, // disconnected sensor should be ignored
            },
          },
        ),
        LogEntry(
          timestamp: DateTime(2026, 12, 4, 22, 0), // oldest: 10 days before Dec 14
          sideData: {
            'right': {
              'heel_pressure': 40.0,
              'ball_pressure': 0.0,
              'heel_temperature': 32.5,
              'ball_temperature': 34.5,
            },
          },
        ),
      ];

      final summary = AnalyticsSummary.fromEntries(
        entries,
        now: DateTime(2026, 12, 14, 9, 0),
      );

      expect(summary.totalReadings, 2);
      expect(summary.avgPressure, closeTo((80.0 + 20.0 + 40.0 + 0.0) / 4, 0.01));
      expect(summary.peakPressure, 80.0);
      expect(summary.avgTemperature, closeTo((36.5 + 32.5 + 34.5) / 3, 0.01));
      expect(summary.minTemperature, 32.5);
      expect(summary.maxTemperature, 36.5);
      expect(summary.timeSpan, '10 days');
    });

    test('returns 1 day when oldest reading was yesterday', () {
      final summary = AnalyticsSummary.fromEntries(
        [
          LogEntry(
            timestamp: DateTime(2026, 12, 13, 23, 59),
            sideData: {
              'right': {'heel_pressure': 10.0, 'heel_temperature': 35.0},
            },
          ),
        ],
        now: DateTime(2026, 12, 14, 0, 5),
      );
      expect(summary.timeSpan, '1 day');
    });
  });

  group('BottomNavBar', () {
    testWidgets('navigates on a single tap for every tab', (tester) async {
      int selected = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) => Scaffold(
              bottomNavigationBar: BottomNavBar(
                currentIndex: selected,
                onTap: (idx) => setState(() => selected = idx),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byIcon(Icons.analytics_rounded));
      await tester.pumpAndSettle();
      expect(selected, 1);

      await tester.tap(find.byIcon(Icons.notifications_rounded));
      await tester.pumpAndSettle();
      expect(selected, 2);

      await tester.tap(find.byIcon(Icons.person_rounded));
      await tester.pumpAndSettle();
      expect(selected, 3);

      await tester.tap(find.byIcon(Icons.grid_view_rounded));
      await tester.pumpAndSettle();
      expect(selected, 0);
    });
  });
}
