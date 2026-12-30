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
}
