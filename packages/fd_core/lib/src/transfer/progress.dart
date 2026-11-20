import '../protocol/error_codes.dart';

enum TransferOutcome { completed, partial, cancelled, failed }

/// §17.7: which way the active transfer runs.
enum TransferDirection { pcToPhone, phoneToPc }

class TransferFailure {
  const TransferFailure({required this.path, required this.code, this.size = 0});

  final String path;
  final FdErrorCode code;
  final int size;
}

class TransferProgress {
  const TransferProgress({
    required this.totalFiles,
    required this.totalBytes,
    required this.doneFiles,
    required this.skippedFiles,
    required this.failedFiles,
    required this.processedBytes,
    this.currentPath,
    required this.currentReceived,
    required this.bps,
  });

  final int totalFiles;
  final int totalBytes;
  final int doneFiles;
  final int skippedFiles;
  final int failedFiles;
  final int processedBytes;
  final String? currentPath;
  final int currentReceived;
  final int bps;

  double get fraction {
    if (totalBytes > 0) return (processedBytes / totalBytes).clamp(0, 1);
    if (totalFiles > 0) return (doneFiles / totalFiles).clamp(0, 1);
    return 1;
  }

  Duration? get remaining {
    if (bps <= 0 || totalBytes <= 0) return null;
    final left = totalBytes - processedBytes;
    if (left <= 0) return Duration.zero;
    return Duration(seconds: (left / bps).ceil());
  }
}

class TransferResult {
  const TransferResult({
    required this.outcome,
    required this.ok,
    required this.skipped,
    required this.failed,
    required this.totalBytes,
    required this.duration,
    required this.failures,
    this.code,
  });

  final TransferOutcome outcome;
  final int ok;
  final int skipped;
  final int failed;
  final int totalBytes;
  final Duration duration;
  final List<TransferFailure> failures;
  final FdErrorCode? code;

  bool get isSuccess => outcome == TransferOutcome.completed;
}
