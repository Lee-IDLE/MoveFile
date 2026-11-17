import 'package:fd_core/fd_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../ui/error_text.dart';
import '../../ui/theme.dart';
import '../../ui/widgets/empty_state.dart';
import '../saf_channel.dart';

class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final MobileScannerController _scanner =
      MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  bool _handled = false;

  @override
  void dispose() {
    _scanner.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    final raw = capture.barcodes.isEmpty ? null : capture.barcodes.first.rawValue;
    if (raw == null) return;
    try {
      final pair = PairUri.parse(raw);
      _handled = true;
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop(pair);
    } on FdError {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(errorText(FdErrorCode.QR_INVALID))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('QR 스캔')),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _scanner,
            onDetect: _onDetect,
            errorBuilder: (context, error) => Center(
              child: EmptyState(
                icon: Icons.no_photography_outlined,
                title: '카메라를 사용할 수 없습니다',
                description: errorText(FdErrorCode.CAMERA_DENIED),
                actionLabel: '설정 열기',
                onAction: SafChannel.openAppSettings,
              ),
            ),
          ),
          IgnorePointer(
            child: Center(
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white, width: 2),
                  borderRadius: BorderRadius.circular(AppTokens.radiusContainer),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: AppTokens.s8,
            child: Text(
              'PC 화면의 QR을 맞춰주세요',
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}
