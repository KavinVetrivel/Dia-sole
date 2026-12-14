import 'dart:io';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import '../models/sensor_reading.dart';
import '../services/analytics_provider.dart';
import '../services/ble_types.dart';
import '../services/pdf_export_service.dart';
import '../services/sensor_data_provider.dart';
import '../services/user_profile_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/primary_button.dart';
import 'personal_info_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  List<BleScannedDevice> _scannedDevices = [];
  bool _isExporting = false;
  bool _isClearing = false;

  @override
  Widget build(BuildContext context) {
    final profile = context.watch<UserProfileProvider>();
    final sensorProvider = context.watch<SensorDataProvider>();
    final hasImage = profile.hasProfileImage;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 100),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const SizedBox(height: 16),
            // Profile Header
            Container(
              height: 108,
              width: 108,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white,
                border: Border.all(color: AppTheme.primaryBlue, width: 3),
                boxShadow: AppTheme.softShadow,
                image: hasImage
                    ? DecorationImage(
                        image: FileImage(File(profile.profileImagePath!)),
                        fit: BoxFit.cover,
                      )
                    : null,
              ),
              child: !hasImage
                  ? Icon(
                      Icons.person_rounded,
                      size: 56,
                      color: AppTheme.primaryBlue.withValues(alpha: 0.7),
                    )
                  : null,
            ),
            const SizedBox(height: 16),
            Text(
              profile.name,
              style: Theme.of(
                context,
              ).textTheme.displayMedium?.copyWith(fontSize: 26),
            ),
            const SizedBox(height: 4),
            Text(
              profile.email,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 32),

            // Settings Section
            _buildSectionHeader("Account Settings"),
            const SizedBox(height: 16),
            _buildSettingTile(
              Icons.person_outline,
              "Personal Information",
              () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const PersonalInfoScreen(),
                  ),
                );
              },
            ),
            _buildSettingTile(
              Icons.devices_rounded,
              "Paired Insoles",
              () => _showPairedInsolesOptions(context),
            ),

            const SizedBox(height: 24),
            _buildSectionHeader("App Preferences"),
            const SizedBox(height: 16),
            _buildSwitchTile(
              Icons.notifications_none_rounded,
              "Push Notifications",
              sensorProvider.pushNotificationsEnabled,
              _handlePushNotificationToggle,
            ),

            const SizedBox(height: 24),
            _buildSectionHeader("Data Management"),
            const SizedBox(height: 16),
            _buildSettingTile(
              Icons.picture_as_pdf_outlined,
              _isExporting
                  ? "Exporting Analytics PDF..."
                  : "Export Health Data (PDF)",
              _isExporting ? null : _handleExportPdf,
            ),
            _buildSettingTile(
              Icons.history_rounded,
              _isClearing ? "Clearing History..." : "Clear History",
              _isClearing ? null : _handleClearHistory,
            ),

            const SizedBox(height: 40),
            PrimaryButton(
              text: "Sign Out",
              onPressed: () {
                Navigator.of(context).pushReplacementNamed('/');
              },
            ),
            const SizedBox(height: 16),
            const Text(
              "App Version 1.0.0",
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handlePushNotificationToggle(bool enabled) async {
    final sensorProvider = context.read<SensorDataProvider>();
    final success = await sensorProvider.setPushNotificationsEnabled(enabled);

    if (!mounted) return;
    if (!success && enabled) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Notification permission is required for real-time anomaly alerts.',
          ),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: 'Settings',
            textColor: Colors.white,
            onPressed: openAppSettings,
          ),
        ),
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          enabled
              ? 'Push notifications enabled for temperature anomalies (> 2.0 °C)'
              : 'Push notifications disabled',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _handleExportPdf() async {
    setState(() => _isExporting = true);
    try {
      final analytics = context.read<AnalyticsProvider>();
      final profile = context.read<UserProfileProvider>();

      if (!analytics.hasLoaded) {
        await analytics.fetchHistoricalData();
      }

      if (analytics.errorMessage != null) {
        throw Exception(analytics.errorMessage);
      }

      final entries = analytics.logEntries;
      final summary = analytics.computeSummary();

      final result = await PdfExportService.exportAnalyticsPdf(
        entries: entries,
        summary: summary,
        userName: profile.name,
        userEmail: profile.email,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('PDF saved to ${result.displayPath}'),
          backgroundColor: Colors.green,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 5),
          action: result.uri.isNotEmpty
              ? SnackBarAction(
                  label: 'Open',
                  textColor: Colors.white,
                  onPressed: () => PdfExportService.openPdf(result.uri),
                )
              : null,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to export PDF: $e'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _handleClearHistory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          'Clear History',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        content: const Text(
          'This will clear all readings and notifications recorded up to now and refresh the app with the latest sensor readings.',
          style: TextStyle(fontSize: 16, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(fontSize: 16)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Clear',
              style: TextStyle(fontSize: 16, color: Colors.redAccent),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isClearing = true);
    try {
      final analytics = context.read<AnalyticsProvider>();
      final sensorProvider = context.read<SensorDataProvider>();

      await analytics.markHistoryCleared();
      await sensorProvider.clearHistoryAndRefreshLatest();
      await analytics.fetchHistoricalData();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'History cleared and updated with the latest readings.',
          ),
          backgroundColor: Colors.green,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to clear history: $e'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _isClearing = false);
    }
  }

  void _showPairedInsolesOptions(BuildContext context) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "Paired Insoles",
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            _buildOptionTile(
              context,
              Icons.bluetooth_searching_rounded,
              "Connect via Bluetooth",
              () {
                Navigator.pop(ctx);
                _requestBluetoothPermission(context);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _requestBluetoothPermission(BuildContext context) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const Center(child: CircularProgressIndicator()),
    );

    try {
      final statuses = await [
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.locationWhenInUse,
      ].request();

      if (!mounted) return;
      Navigator.of(context).pop();

      final scanGranted =
          statuses[Permission.bluetoothScan]?.isGranted ?? false;
      final connectGranted =
          statuses[Permission.bluetoothConnect]?.isGranted ?? false;
      final locationGranted =
          statuses[Permission.locationWhenInUse]?.isGranted ?? false;

      if (scanGranted && connectGranted) {
        if (!mounted) return;
        _scanForDevices(context);
        return;
      }

      if ((scanGranted || connectGranted) && locationGranted) {
        if (!mounted) return;
        _scanForDevices(context);
        return;
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Bluetooth permissions are required to scan for insoles. Please allow Bluetooth and Location permissions.',
          ),
          backgroundColor: Colors.red,
          action: SnackBarAction(
            label: 'Settings',
            textColor: Colors.white,
            onPressed: openAppSettings,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Permission request failed: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _scanForDevices(BuildContext context) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const Center(
        child: Card(
          child: Padding(
            padding: EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 16),
                Text(
                  "Scanning for nearby insoles...",
                  style: TextStyle(fontSize: 16),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    try {
      final provider = context.read<SensorDataProvider>();
      final devices = await provider.scanForDevices();

      if (!mounted) return;
      Navigator.of(context).pop();

      setState(() {
        _scannedDevices = devices;
      });

      _showDeviceList(context);
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Scan failed: $e"), backgroundColor: Colors.red),
      );
    }
  }

  void _showDeviceList(BuildContext context) {
    if (_scannedDevices.isEmpty) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text(
            "No Devices Found",
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          content: const Text(
            "No DiaSole insoles were found. Make sure they are powered on and in pairing mode.",
            style: TextStyle(fontSize: 16),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text("OK", style: TextStyle(fontSize: 16)),
            ),
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                _scanForDevices(context);
              },
              child: const Text("Retry", style: TextStyle(fontSize: 16)),
            ),
          ],
        ),
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Container(
        padding: const EdgeInsets.all(24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "Select Insole to Connect",
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              ..._scannedDevices.map((device) {
                final sideLabel = device.identifiedSide?.name ?? "Unknown";
                final subtitle =
                    "Signal: ${device.rssi} dBm | Side: $sideLabel";
                return _buildDeviceListTile(ctx, device, subtitle);
              }),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDeviceListTile(
    BuildContext context,
    BleScannedDevice device,
    String subtitle,
  ) {
    return ListTile(
      leading: const Icon(Icons.bluetooth, color: AppTheme.primaryBlue),
      title: Text(
        device.name,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 17),
      ),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 14)),
      onTap: () {
        Navigator.pop(context);
        _connectToDevice(context, device);
      },
    );
  }

  void _connectToDevice(BuildContext context, BleScannedDevice device) {
    var selectedSide = device.identifiedSide;
    if (selectedSide == null) {
      _showSideSelectionDialog(context, device);
    } else {
      _performConnection(context, device, selectedSide);
    }
  }

  void _showSideSelectionDialog(BuildContext context, BleScannedDevice device) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          "Select Foot Side",
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        content: Text(
          "Which foot is ${device.name} for?",
          style: const TextStyle(fontSize: 16),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _performConnection(context, device, DeviceSide.left);
            },
            child: const Text("Left Foot", style: TextStyle(fontSize: 16)),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _performConnection(context, device, DeviceSide.right);
            },
            child: const Text("Right Foot", style: TextStyle(fontSize: 16)),
          ),
        ],
      ),
    );
  }

  void _performConnection(
    BuildContext context,
    BleScannedDevice device,
    DeviceSide side,
  ) async {
    try {
      final provider = context.read<SensorDataProvider>();
      await provider.connectToDevice(device.device, side);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Connected to ${device.name} as ${side.name}"),
          backgroundColor: Colors.green,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Connection failed: $e"),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Widget _buildOptionTile(
    BuildContext context,
    IconData icon,
    String title,
    VoidCallback onTap,
  ) {
    return ListTile(
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: AppTheme.primaryBlue.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, color: AppTheme.primaryBlue),
      ),
      title: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 17),
      ),
      trailing: const Icon(
        Icons.arrow_forward_ios_rounded,
        size: 16,
        color: Colors.grey,
      ),
      onTap: onTap,
    );
  }

  Widget _buildSectionHeader(String title) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Text(
        title.toUpperCase(),
        style: const TextStyle(
          color: AppTheme.textSecondary,
          fontWeight: FontWeight.bold,
          fontSize: 14,
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Widget _buildSettingTile(IconData icon, String title, VoidCallback? onTap) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12.0),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: AppTheme.softShadow,
        ),
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            onTap: onTap,
            leading: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.background,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, color: AppTheme.textPrimary, size: 22),
            ),
            title: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 17),
            ),
            trailing: const Icon(
              Icons.arrow_forward_ios_rounded,
              size: 16,
              color: AppTheme.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSwitchTile(
    IconData icon,
    String title,
    bool value,
    Function(bool) onChanged,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12.0),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: AppTheme.softShadow,
        ),
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            leading: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.background,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, color: AppTheme.textPrimary, size: 22),
            ),
            title: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 17),
            ),
            trailing: Switch(
              value: value,
              activeThumbColor: AppTheme.primaryBlue,
              onChanged: onChanged,
            ),
          ),
        ),
      ),
    );
  }
}
