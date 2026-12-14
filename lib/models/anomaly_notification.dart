import 'package:flutter/foundation.dart';

/// Represents a detected temperature asymmetry anomaly (> 2.0 °C difference
/// between corresponding points on the left and right feet).
@immutable
class AnomalyNotification {
  final String id;
  final String zone;
  final String highSide;
  final double leftTemp;
  final double rightTemp;
  final double difference;
  final DateTime timestamp;

  const AnomalyNotification({
    required this.id,
    required this.zone,
    required this.highSide,
    required this.leftTemp,
    required this.rightTemp,
    required this.difference,
    required this.timestamp,
  });

  String get title => 'Temperature Anomaly: $zone';

  String get description =>
      '${difference.toStringAsFixed(1)} °C difference detected between left '
      '(${leftTemp.toStringAsFixed(1)} °C) and right (${rightTemp.toStringAsFixed(1)} °C) feet. '
      '$highSide foot is warmer.';

  Map<String, dynamic> toJson() => {
        'id': id,
        'zone': zone,
        'highSide': highSide,
        'leftTemp': leftTemp,
        'rightTemp': rightTemp,
        'difference': difference,
        'timestamp': timestamp.toIso8601String(),
      };

  factory AnomalyNotification.fromJson(Map<String, dynamic> json) {
    return AnomalyNotification(
      id: json['id'] as String,
      zone: json['zone'] as String,
      highSide: json['highSide'] as String,
      leftTemp: (json['leftTemp'] as num).toDouble(),
      rightTemp: (json['rightTemp'] as num).toDouble(),
      difference: (json['difference'] as num).toDouble(),
      timestamp: DateTime.parse(json['timestamp'] as String),
    );
  }
}
