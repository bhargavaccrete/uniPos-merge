import 'package:flutter/material.dart';

import 'package:billberrylite/util/color.dart';

/// Shown in place of a widget that failed to build, in release and profile
/// builds only (debug keeps Flutter's red error screen). Installed by
/// ErrorCapture as ErrorWidget.builder; the error itself is already logged.
///
/// Must never throw: no stores, works without a Navigator, and shrinks to an
/// icon when it is given a tiny space (e.g. one list cell).
class AppErrorView extends StatelessWidget {
  const AppErrorView({super.key});

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: LayoutBuilder(
        builder: (context, box) {
          final tiny = box.maxHeight < 220 || box.maxWidth < 220;
          return Material(
            color: AppColors.surfaceLight,
            child: tiny
                ? const Center(
                    child: Icon(Icons.error_outline_rounded,
                        color: AppColors.danger, size: 20),
                  )
                : const _FullError(),
          );
        },
      ),
    );
  }
}

class _FullError extends StatelessWidget {
  const _FullError();

  void _back(BuildContext context) {
    try {
      Navigator.maybeOf(context)?.maybePop();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final canGoBack = Navigator.maybeOf(context)?.canPop() ?? false;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline_rounded,
                color: AppColors.danger, size: 40),
            const SizedBox(height: 12),
            const Text(
              'Something went wrong on this screen',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            const Text(
              'The problem was recorded. Go back and try again.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
            if (canGoBack) ...[
              const SizedBox(height: 16),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () => _back(context),
                child: const Text('Go back'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
