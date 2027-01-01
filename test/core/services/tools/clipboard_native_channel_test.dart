import 'package:Kelivo/core/services/tools/clipboard_mime_contract.dart';
import 'package:Kelivo/core/services/tools/clipboard_native_channel.dart';
import 'package:Kelivo/core/services/tools/tool_capability_contract.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(ClipboardNativeChannel.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<String> calls;

  void mockHandler(Future<Object?> Function(MethodCall call) handler) {
    calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return handler(call);
    });
  }

  ClipboardNativeChannel service({ToolPlatform? platform}) =>
      ClipboardNativeChannel(
        channel: channel,
        platform: platform ?? ToolPlatform.android,
      );

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('describe classifies MIME types and carries no content', () async {
    mockHandler((call) async {
      expect(call.method, 'describe');
      return {
        'mimeTypes': [
          'text/plain',
          'text/html; charset=utf-8',
          'image/png',
          'application/pdf',
          'image/png',
        ],
      };
    });

    final result = await service().describe();

    expect(result.available, isTrue);
    expect(result.degradation, isNull);
    expect(result.mimeTypes, [
      'text/plain',
      'text/html; charset=utf-8',
      'image/png',
      'application/pdf',
      'image/png',
    ]);
    expect(result.kinds, [
      ClipboardPayloadKind.text,
      ClipboardPayloadKind.html,
      ClipboardPayloadKind.image,
    ]);
    expect(result.toJson().keys, isNot(contains('content')));
    expect(calls, ['describe']);
  });

  test(
    'unauthorized image and file checks do not invoke the channel',
    () async {
      mockHandler((call) async {
        fail('channel should not be invoked for ${call.method}');
      });
      final clipboard = service();

      final image = clipboard.imageReadAdmission();
      expect(image.kind, ClipboardPayloadKind.image);
      expect(image.admission, ClipboardReadAdmission.authorizationRequired);
      expect(image.allowed, isFalse);
      expect(image.reason, 'authorization_required');

      final file = clipboard.fileReadAdmission();
      expect(file.kind, ClipboardPayloadKind.file);
      expect(file.admission, ClipboardReadAdmission.unsupported);
      expect(file.allowed, isFalse);
      expect(file.reason, 'unsupported_platform');

      expect(calls, isEmpty);
    },
  );

  test('unsupported platform read returns the contract decision', () async {
    mockHandler((call) async {
      fail('channel should not be invoked for ${call.method}');
    });

    final result = await service(
      platform: ToolPlatform.web,
    ).readHtml(authorized: true);

    expect(result.allowed, isFalse);
    expect(result.value, isNull);
    expect(result.degradation, isNull);
    expect(result.decision.admission, ClipboardReadAdmission.unsupported);
    expect(result.decision.reason, 'unsupported_platform');
    expect(calls, isEmpty);
  });

  test('readUri returns the URI string and maps null', () async {
    Object? reply = 'https://example.com/page';
    mockHandler((call) async {
      expect(call.method, 'readUri');
      return reply;
    });
    final clipboard = service();

    final value = await clipboard.readUri(authorized: false);
    expect(value.allowed, isTrue);
    expect(value.degraded, isFalse);
    expect(value.hasValue, isTrue);
    expect(value.value, 'https://example.com/page');

    reply = null;
    final absent = await clipboard.readUri(authorized: false);
    expect(absent.allowed, isTrue);
    expect(absent.degraded, isFalse);
    expect(absent.hasValue, isFalse);
    expect(absent.value, isNull);

    expect(calls, ['readUri', 'readUri']);
  });

  test('readHtml returns the HTML string and maps null', () async {
    Object? reply = '<p>hello</p>';
    mockHandler((call) async {
      expect(call.method, 'readHtml');
      return reply;
    });
    final clipboard = service();

    final value = await clipboard.readHtml(authorized: false);
    expect(value.allowed, isTrue);
    expect(value.degraded, isFalse);
    expect(value.value, '<p>hello</p>');

    reply = null;
    final absent = await clipboard.readHtml(authorized: false);
    expect(absent.allowed, isTrue);
    expect(absent.degraded, isFalse);
    expect(absent.value, isNull);

    expect(calls, ['readHtml', 'readHtml']);
  });

  test('MissingPluginException degrades to typed results', () async {
    mockHandler((call) async {
      throw MissingPluginException('not registered');
    });
    final clipboard = service();

    final description = await clipboard.describe();
    expect(description.available, isFalse);
    expect(description.mimeTypes, isEmpty);
    expect(description.kinds, isEmpty);
    expect(description.degradation, isNotNull);
    expect(description.degradation!.supported, isFalse);
    expect(description.degradation!.code, 'native_channel_unavailable');

    final uri = await clipboard.readUri(authorized: false);
    expect(uri.allowed, isTrue);
    expect(uri.value, isNull);
    expect(uri.degraded, isTrue);
    expect(uri.degradation!.supported, isFalse);
    expect(uri.degradation!.code, 'native_channel_unavailable');
    expect(uri.degradation!.requestedKind, ClipboardPayloadKind.uri);
    expect(uri.degradation!.rejected, isTrue);

    final html = await clipboard.readHtml(authorized: false);
    expect(html.degraded, isTrue);
    expect(html.degradation!.requestedKind, ClipboardPayloadKind.html);
    expect(calls, ['describe', 'readUri', 'readHtml']);
  });

  test('PlatformException degrades to typed results', () async {
    mockHandler((call) async {
      throw PlatformException(code: 'clipboard_unavailable');
    });
    final clipboard = service();

    final description = await clipboard.describe();
    expect(description.available, isFalse);
    expect(description.degradation!.code, 'native_channel_error');
    expect(description.degradation!.supported, isFalse);

    final html = await clipboard.readHtml(authorized: false);
    expect(html.degraded, isTrue);
    expect(html.value, isNull);
    expect(html.degradation!.code, 'native_channel_error');
    expect(html.degradation!.supported, isFalse);
    expect(html.degradation!.requestedKind, ClipboardPayloadKind.html);
  });

  test('unauthorized metadata reads do not invoke the channel', () async {
    mockHandler((call) async {
      fail('channel should not be invoked for ${call.method}');
    });
    final clipboard = service();

    final image = await clipboard.readImageMetadata(authorized: false);
    expect(image.allowed, isFalse);
    expect(image.metadata, isNull);
    expect(image.degradation, isNull);
    expect(
      image.decision.admission,
      ClipboardReadAdmission.authorizationRequired,
    );
    expect(image.decision.reason, 'authorization_required');

    final file = await service(
      platform: ToolPlatform.linux,
    ).readFileMetadata(authorized: false);
    expect(file.allowed, isFalse);
    expect(file.metadata, isNull);
    expect(file.degradation, isNull);
    expect(
      file.decision.admission,
      ClipboardReadAdmission.authorizationRequired,
    );
    expect(file.decision.reason, 'authorization_required');
    expect(calls, isEmpty);
  });

  test('authorized metadata reads return parsed metadata only', () async {
    mockHandler((call) async {
      switch (call.method) {
        case 'readImageMeta':
          return <String, Object?>{
            'mimeType': 'image/png',
            'size': 2048,
            'width': 640,
            'height': 480,
            'uri': 'content://secret/image',
            'content': 'bytes',
          };
        case 'readFileMeta':
          return <String, Object?>{
            'mimeType': 'application/pdf',
            'size': 4096,
            'displayName': 'report.pdf',
            'uri': 'content://secret/file',
            'content': 'bytes',
          };
        default:
          fail('Unexpected platform call: ${call.method}');
      }
    });
    final clipboard = service();

    final image = await clipboard.readImageMetadata(authorized: true);
    expect(image.allowed, isTrue);
    expect(image.degraded, isFalse);
    expect(image.metadata, {
      'mimeType': 'image/png',
      'size': 2048,
      'width': 640,
      'height': 480,
    });

    final file = await service(
      platform: ToolPlatform.linux,
    ).readFileMetadata(authorized: true);
    expect(file.allowed, isTrue);
    expect(file.degraded, isFalse);
    expect(file.metadata, {
      'mimeType': 'application/pdf',
      'size': 4096,
      'displayName': 'report.pdf',
    });
    expect(file.metadata!.containsKey('content'), isFalse);
    expect(file.metadata!.containsKey('uri'), isFalse);
    expect(calls, ['readImageMeta', 'readFileMeta']);
  });

  test('authorized metadata read maps absent metadata to null', () async {
    mockHandler((call) async => null);
    final result = await service().readImageMetadata(authorized: true);

    expect(result.allowed, isTrue);
    expect(result.hasMetadata, isFalse);
    expect(result.metadata, isNull);
    expect(result.degraded, isFalse);
  });

  test('metadata reads degrade on channel failures', () async {
    mockHandler((call) async {
      throw MissingPluginException('not registered');
    });
    final clipboard = service();

    final missingImage = await clipboard.readImageMetadata(authorized: true);
    expect(missingImage.allowed, isTrue);
    expect(missingImage.metadata, isNull);
    expect(missingImage.degraded, isTrue);
    expect(missingImage.degradation!.code, 'native_channel_unavailable');
    expect(missingImage.degradation!.requestedKind, ClipboardPayloadKind.image);

    mockHandler((call) async {
      throw PlatformException(code: 'clipboard_unavailable');
    });
    final failedFile = await service(
      platform: ToolPlatform.linux,
    ).readFileMetadata(authorized: true);
    expect(failedFile.allowed, isTrue);
    expect(failedFile.metadata, isNull);
    expect(failedFile.degraded, isTrue);
    expect(failedFile.degradation!.code, 'native_channel_error');
    expect(failedFile.degradation!.requestedKind, ClipboardPayloadKind.file);
  });

  test(
    'unsupported metadata read returns contract decision without call',
    () async {
      mockHandler((call) async {
        fail('channel should not be invoked for ${call.method}');
      });
      final result = await service(
        platform: ToolPlatform.web,
      ).readImageMetadata(authorized: true);

      expect(result.allowed, isFalse);
      expect(result.metadata, isNull);
      expect(result.degradation, isNull);
      expect(result.decision.admission, ClipboardReadAdmission.unsupported);
      expect(calls, isEmpty);
    },
  );

  test('unauthorized content reads do not invoke the channel', () async {
    mockHandler((call) async {
      fail('channel should not be invoked for ${call.method}');
    });
    final clipboard = service();

    final image = await clipboard.readImageContent(authorized: false);
    expect(image.allowed, isFalse);
    expect(image.metadata, isNull);
    expect(image.bytes, isNull);
    expect(image.tooLarge, isFalse);
    expect(image.degradation, isNull);
    expect(
      image.decision.admission,
      ClipboardReadAdmission.authorizationRequired,
    );
    expect(image.decision.reason, 'authorization_required');

    final file = await service(
      platform: ToolPlatform.linux,
    ).readFileContent(authorized: false);
    expect(file.allowed, isFalse);
    expect(file.metadata, isNull);
    expect(file.bytes, isNull);
    expect(file.tooLarge, isFalse);
    expect(
      file.decision.admission,
      ClipboardReadAdmission.authorizationRequired,
    );
    expect(calls, isEmpty);
  });

  test('authorized content reads return metadata and raw bytes only', () async {
    final imageBytes = Uint8List.fromList([137, 80, 78, 71, 1, 2, 3]);
    final fileBytes = Uint8List.fromList([37, 80, 68, 70]);
    mockHandler((call) async {
      switch (call.method) {
        case 'readImageContent':
          return <String, Object?>{
            'mimeType': 'image/png',
            'size': 7,
            'width': 640,
            'height': 480,
            'bytes': imageBytes,
            'uri': 'content://secret/image',
            'content': 'not-a-metadata-key',
          };
        case 'readFileContent':
          return <String, Object?>{
            'mimeType': 'application/pdf',
            'size': 4,
            'displayName': 'report.pdf',
            'bytes': fileBytes,
            'uri': 'content://secret/file',
          };
        default:
          fail('Unexpected platform call: ${call.method}');
      }
    });
    final clipboard = service();

    final image = await clipboard.readImageContent(authorized: true);
    expect(image.allowed, isTrue);
    expect(image.degraded, isFalse);
    expect(image.tooLarge, isFalse);
    expect(image.metadata, {
      'mimeType': 'image/png',
      'size': 7,
      'width': 640,
      'height': 480,
    });
    expect(image.bytes, imageBytes);
    expect(image.metadata!.containsKey('uri'), isFalse);

    final file = await service(
      platform: ToolPlatform.linux,
    ).readFileContent(authorized: true);
    expect(file.allowed, isTrue);
    expect(file.degraded, isFalse);
    expect(file.tooLarge, isFalse);
    expect(file.metadata, {
      'mimeType': 'application/pdf',
      'size': 4,
      'displayName': 'report.pdf',
    });
    expect(file.bytes, fileBytes);
    expect(file.metadata!.containsKey('uri'), isFalse);
    expect(calls, ['readImageContent', 'readFileContent']);
  });

  test('native tooLarge content result exposes no bytes', () async {
    mockHandler((call) async {
      return <String, Object?>{
        'mimeType': 'image/png',
        'size': ClipboardNativeChannel.maxContentBytes + 1,
        'tooLarge': true,
      };
    });

    final result = await service().readImageContent(authorized: true);

    expect(result.allowed, isTrue);
    expect(result.tooLarge, isTrue);
    expect(result.bytes, isNull);
    expect(
      result.metadata?['size'],
      ClipboardNativeChannel.maxContentBytes + 1,
    );
  });

  test('Dart side drops over-cap bytes and marks tooLarge', () async {
    final oversized = Uint8List(ClipboardNativeChannel.maxContentBytes + 1);
    mockHandler((call) async {
      return <String, Object?>{
        'mimeType': 'image/png',
        'size': oversized.length,
        'bytes': oversized,
      };
    });

    final result = await service().readImageContent(authorized: true);

    expect(result.allowed, isTrue);
    expect(result.tooLarge, isTrue);
    expect(result.bytes, isNull);
    expect(result.metadata?['size'], oversized.length);
  });

  test('content reads map null result and channel failures', () async {
    mockHandler((call) async => null);
    final absent = await service().readImageContent(authorized: true);
    expect(absent.allowed, isTrue);
    expect(absent.metadata, isNull);
    expect(absent.bytes, isNull);
    expect(absent.tooLarge, isFalse);
    expect(absent.degraded, isFalse);

    mockHandler((call) async {
      throw MissingPluginException('not registered');
    });
    final missing = await service(
      platform: ToolPlatform.linux,
    ).readFileContent(authorized: true);
    expect(missing.allowed, isTrue);
    expect(missing.bytes, isNull);
    expect(missing.degraded, isTrue);
    expect(missing.degradation!.code, 'native_channel_unavailable');
    expect(missing.degradation!.requestedKind, ClipboardPayloadKind.file);

    mockHandler((call) async {
      throw PlatformException(code: 'clipboard_unavailable');
    });
    final failed = await service().readImageContent(authorized: true);
    expect(failed.allowed, isTrue);
    expect(failed.bytes, isNull);
    expect(failed.degraded, isTrue);
    expect(failed.degradation!.code, 'native_channel_error');
    expect(failed.degradation!.requestedKind, ClipboardPayloadKind.image);
  });
}
