import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/constants/app_constants.dart';
import '../../../shared/widgets/user_avatar.dart';
import '../domain/qr_friend_payload.dart';

/// Shows a bottom sheet displaying the current user's scannable friend QR code.
Future<void> showMyQrCodeSheet(
  BuildContext context, {
  required String displayName,
  required String username,
  required Color avatarColor,
  String? initials,
  String? imageUrl,
}) {
  final payload = QrFriendPayload.buildPayload(username);

  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          AppConstants.spaceLg,
          AppConstants.spaceSm,
          AppConstants.spaceLg,
          AppConstants.spaceXl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            UserAvatar(
              name: displayName,
              initials: initials,
              imageUrl: imageUrl,
              backgroundColor: avatarColor,
              radius: 28,
            ),
            const SizedBox(height: AppConstants.spaceSm),
            Text(
              displayName,
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 2),
            Text(
              '@$username',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: AppConstants.spaceLg),
            Container(
              padding: const EdgeInsets.all(AppConstants.spaceMd),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(AppConstants.radiusLg),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 16,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: QrImageView(
                data: payload,
                version: QrVersions.auto,
                size: 210,
                backgroundColor: Colors.white,
                eyeStyle: const QrEyeStyle(
                  eyeShape: QrEyeShape.square,
                  color: Colors.black,
                ),
                dataModuleStyle: const QrDataModuleStyle(
                  dataModuleShape: QrDataModuleShape.square,
                  color: Colors.black,
                ),
              ),
            ),
            const SizedBox(height: AppConstants.spaceMd),
            Text(
              'Have a friend scan this QR code in Find People to start a chat instantly.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppConstants.spaceMd),
            OutlinedButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: '@$username'));
                if (sheetContext.mounted) {
                  Navigator.of(sheetContext).pop();
                }
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Username copied')),
                  );
                }
              },
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: const Text('Copy @username'),
            ),
          ],
        ),
      );
    },
  );
}

/// Full-screen camera scanner that pops with the parsed username on detection.
class QrFriendScannerScreen extends StatefulWidget {
  const QrFriendScannerScreen({super.key});

  @override
  State<QrFriendScannerScreen> createState() => _QrFriendScannerScreenState();
}

class _QrFriendScannerScreenState extends State<QrFriendScannerScreen> {
  final MobileScannerController _controller = MobileScannerController();
  bool _handled = false;
  DateTime? _lastInvalidNotice;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.isEmpty) continue;

      final username = QrFriendPayload.parseUsername(raw);
      if (username != null) {
        _handled = true;
        Navigator.of(context).pop(username);
        return;
      }

      final now = DateTime.now();
      if (_lastInvalidNotice == null ||
          now.difference(_lastInvalidNotice!) > const Duration(seconds: 2)) {
        _lastInvalidNotice = now;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Not a valid ChatConnect QR code')),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Scan Friend QR'),
        actions: [
          ValueListenableBuilder<MobileScannerState>(
            valueListenable: _controller,
            builder: (context, state, _) {
              final torchOn = state.torchState == TorchState.on;
              return IconButton(
                tooltip: torchOn ? 'Turn off flash' : 'Turn on flash',
                onPressed: () => _controller.toggleTorch(),
                icon: Icon(
                  torchOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                ),
              );
            },
          ),
        ],
      ),
      body: Stack(
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppConstants.spaceLg),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.videocam_off_outlined,
                        size: 48,
                        color: theme.colorScheme.error,
                      ),
                      const SizedBox(height: AppConstants.spaceMd),
                      Text(
                        'Camera unavailable',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: AppConstants.spaceXs),
                      Text(
                        error.errorDetails?.message ??
                            'Please grant camera permission or use username search.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          IgnorePointer(
            child: Center(
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  border: Border.all(
                    color: theme.colorScheme.primary,
                    width: 3,
                  ),
                  borderRadius: BorderRadius.circular(AppConstants.radiusLg),
                ),
              ),
            ),
          ),
          Positioned(
            left: AppConstants.spaceLg,
            right: AppConstants.spaceLg,
            bottom: AppConstants.spaceXl,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppConstants.spaceMd,
                  vertical: AppConstants.spaceSm,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(AppConstants.radiusMd),
                ),
                child: const Text(
                  'Align a friend\'s ChatConnect QR code inside the frame',
                  style: TextStyle(color: Colors.white),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
