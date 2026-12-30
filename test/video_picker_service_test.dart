import 'package:arcform_ai/core/services/video_picker_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.arcform.shotcoach/video_picker');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  group('VideoPickerService (native iOS bridge)', () {
    test('gallery sends source=gallery and maxDurationSec=null', () async {
      MethodCall? receivedCall;
      messenger.setMockMethodCallHandler(channel, (call) async {
        receivedCall = call;
        return '/tmp/arcform_video_123.mov';
      });

      final service = VideoPickerService(
        channel: channel,
        forceNativeIos: true,
      );
      final path = await service.pickVideo(source: ImageSource.gallery);

      expect(receivedCall?.method, 'pickVideo');
      expect(
        receivedCall?.arguments,
        <String, dynamic>{'source': 'gallery', 'maxDurationSec': null},
      );
      expect(path, '/tmp/arcform_video_123.mov');
    });

    test('camera sends source=camera and maxDurationSec=12', () async {
      MethodCall? receivedCall;
      messenger.setMockMethodCallHandler(channel, (call) async {
        receivedCall = call;
        return '/tmp/arcform_video_456.mp4';
      });

      final service = VideoPickerService(
        channel: channel,
        forceNativeIos: true,
      );
      final path = await service.pickVideo(
        source: ImageSource.camera,
        maxDuration: const Duration(seconds: 12),
      );

      expect(receivedCall?.method, 'pickVideo');
      expect(
        receivedCall?.arguments,
        <String, dynamic>{'source': 'camera', 'maxDurationSec': 12},
      );
      expect(path, '/tmp/arcform_video_456.mp4');
    });

    test('returns null when user cancels', () async {
      messenger.setMockMethodCallHandler(channel, (_) async => null);

      final service = VideoPickerService(
        channel: channel,
        forceNativeIos: true,
      );
      final path = await service.pickVideo(source: ImageSource.gallery);

      expect(path, isNull);
    });

    test('propagates PlatformException with code and message', () async {
      messenger.setMockMethodCallHandler(channel, (_) async {
        throw PlatformException(
          code: 'VIDEO_IMPORT_ERROR',
          message: 'Underlying copy failure',
        );
      });

      final service = VideoPickerService(
        channel: channel,
        forceNativeIos: true,
      );

      await expectLater(
        () => service.pickVideo(source: ImageSource.gallery),
        throwsA(
          isA<PlatformException>()
              .having((e) => e.code, 'code', 'VIDEO_IMPORT_ERROR')
              .having((e) => e.message, 'message', 'Underlying copy failure'),
        ),
      );
    });
  });
}
