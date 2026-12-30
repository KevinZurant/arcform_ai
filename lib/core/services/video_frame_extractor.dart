import 'package:flutter/services.dart';

/// Metadata for a single JPEG frame extracted from a local video clip.
class ExtractedFrame {
  final String path;
  final int timestampMs;
  final int width;
  final int height;

  const ExtractedFrame({
    required this.path,
    required this.timestampMs,
    required this.width,
    required this.height,
  });

  factory ExtractedFrame.fromMap(Map<dynamic, dynamic> map) {
    return ExtractedFrame(
      path: map['path'] as String,
      timestampMs: (map['timestampMs'] as num).toInt(),
      width: (map['width'] as num?)?.toInt() ?? 720,
      height: (map['height'] as num?)?.toInt() ?? 1280,
    );
  }
}

/// Abstract contract for extracting still image frames from a video file.
abstract class VideoFrameExtractor {
  Future<List<ExtractedFrame>> extractFrames(
    String videoPath, {
    int targetFps = 15,
    int maxDurationSec = 10,
  });

  Future<List<ExtractedFrame>> extractFramesAtTimestamps(
    String videoPath,
    List<int> timestampsMs,
  );
}

/// Production implementation backed by the lightweight native bridges in
/// `native_bridges/android/VideoFrameExtractor.kt` and
/// `native_bridges/ios/VideoFrameExtractor.swift`.
class MethodChannelVideoFrameExtractor implements VideoFrameExtractor {
  static const MethodChannel _channel =
      MethodChannel('com.arcform.shotcoach/frame_extractor');

  const MethodChannelVideoFrameExtractor();

  @override
  Future<List<ExtractedFrame>> extractFrames(
    String videoPath, {
    int targetFps = 15,
    int maxDurationSec = 10,
  }) async {
    try {
      final raw = await _channel.invokeListMethod<dynamic>(
        'extractFrames',
        <String, dynamic>{
          'videoPath': videoPath,
          'targetFps': targetFps,
          'maxDurationSec': maxDurationSec,
        },
      );

      if (raw == null || raw.isEmpty) {
        throw const FrameExtractionException(
          'No frames were extracted from the selected video.',
        );
      }

      return raw
          .whereType<Map<dynamic, dynamic>>()
          .map(ExtractedFrame.fromMap)
          .toList();
    } on MissingPluginException {
      throw const FrameExtractionException(
        'Native VideoFrameExtractor bridge is not registered yet. '
        'Copy the bridge file from native_bridges/ after running '
        'scripts/bootstrap_platforms.ps1, or explore the Demo Shot.',
      );
    } on PlatformException catch (e) {
      throw FrameExtractionException(
        e.message ?? 'Failed to extract video frames (${e.code}).',
      );
    }
  }

  @override
  Future<List<ExtractedFrame>> extractFramesAtTimestamps(
    String videoPath,
    List<int> timestampsMs,
  ) async {
    if (timestampsMs.isEmpty) return const [];
    try {
      final raw = await _channel.invokeListMethod<dynamic>(
        'extractFramesAtTimestamps',
        <String, dynamic>{
          'videoPath': videoPath,
          'timestampsMs': timestampsMs,
        },
      );

      if (raw == null || raw.isEmpty) {
        throw const FrameExtractionException(
          'No frames were extracted for the highlight clip.',
        );
      }

      return raw
          .whereType<Map<dynamic, dynamic>>()
          .map(ExtractedFrame.fromMap)
          .toList();
    } on MissingPluginException {
      throw const FrameExtractionException(
        'Native VideoFrameExtractor bridge is not registered.',
      );
    } on PlatformException catch (e) {
      throw FrameExtractionException(
        e.message ?? 'Failed to extract highlight frames (${e.code}).',
      );
    }
  }
}

class FrameExtractionException implements Exception {
  final String message;

  const FrameExtractionException(this.message);

  @override
  String toString() => message;
}
