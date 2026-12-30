import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

/// Platform-aware video picker that uses a hardened native iOS bridge
/// (`PHPickerViewController` + `UIImagePickerController`) to avoid upstream
/// `image_picker_ios` temp-file caching bugs, while delegating to
/// `image_picker` on Android and Web.
class VideoPickerService {
  static const MethodChannel _defaultChannel =
      MethodChannel('com.arcform.shotcoach/video_picker');

  final MethodChannel _channel;
  final ImagePicker _fallbackPicker;
  final bool? _forceNativeIos;

  VideoPickerService({
    MethodChannel? channel,
    ImagePicker? fallbackPicker,
    bool? forceNativeIos,
  })  : _channel = channel ?? _defaultChannel,
        _fallbackPicker = fallbackPicker ?? ImagePicker(),
        _forceNativeIos = forceNativeIos;

  bool get _useNativeIos =>
      _forceNativeIos ??
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS);

  Future<String?> pickVideo({
    required ImageSource source,
    Duration? maxDuration,
  }) async {
    if (_useNativeIos) {
      try {
        return await _channel.invokeMethod<String>(
          'pickVideo',
          <String, dynamic>{
            'source': source == ImageSource.camera ? 'camera' : 'gallery',
            'maxDurationSec': maxDuration?.inSeconds,
          },
        );
      } on MissingPluginException {
        final file = await _fallbackPicker.pickVideo(
          source: source,
          maxDuration: maxDuration,
        );
        return file?.path;
      }
    }

    final file = await _fallbackPicker.pickVideo(
      source: source,
      maxDuration: maxDuration,
    );
    return file?.path;
  }
}
