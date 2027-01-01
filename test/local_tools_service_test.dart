import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:Kelivo/core/models/assistant.dart';
import 'package:Kelivo/core/models/health_data_type.dart';
import 'package:Kelivo/core/services/tools/clipboard_native_channel.dart';
import 'package:Kelivo/features/home/services/health_data_selection.dart';
import 'package:Kelivo/features/home/services/local_tools_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Assistant local tools', () {
    const localToolsAssistant = Assistant(
      id: 'a1',
      name: 'Assistant',
      localToolIds: [
        LocalToolNames.timeInfo,
        LocalToolNames.clipboard,
        LocalToolNames.textToSpeech,
        LocalToolNames.askUser,
      ],
    );

    setUp(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
      DeviceLocalTools.debugResetIosCapabilities();
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
      DeviceLocalTools.debugResetIosCapabilities();
    });

    test('assistant defaults to no local tools', () {
      const assistant = Assistant(id: 'a1', name: 'Assistant');

      expect(assistant.localToolIds, isEmpty);
    });

    test('assistant defaults to web search disabled', () {
      const assistant = Assistant(id: 'a1', name: 'Assistant');

      expect(assistant.searchEnabled, isFalse);
    });

    test('assistant json keeps missing local tools disabled', () {
      final assistant = Assistant.fromJson(const {
        'id': 'a1',
        'name': 'Assistant',
      });

      expect(assistant.localToolIds, isEmpty);
    });

    test('assistant json keeps missing web search disabled', () {
      final assistant = Assistant.fromJson(const {
        'id': 'a1',
        'name': 'Assistant',
      });

      expect(assistant.searchEnabled, isFalse);
    });

    test('assistant json round trips enabled web search', () {
      const assistant = Assistant(
        id: 'a1',
        name: 'Assistant',
        searchEnabled: true,
      );

      final decoded = Assistant.fromJson(assistant.toJson());

      expect(decoded.searchEnabled, isTrue);
    });

    test('assistant json round trips enabled local tools', () {
      const assistant = Assistant(
        id: 'a1',
        name: 'Assistant',
        localToolIds: [LocalToolNames.timeInfo, LocalToolNames.clipboard],
      );

      final decoded = Assistant.fromJson(assistant.toJson());

      expect(decoded.localToolIds, const [
        LocalToolNames.timeInfo,
        LocalToolNames.clipboard,
      ]);
    });

    test(
      'builds enabled local tool definitions only when model supports tools',
      () {
        final disabled = LocalToolsService.buildToolDefinitions(
          assistant: const Assistant(id: 'a2', name: 'Assistant'),
          supportsTools: true,
        );
        final unsupported = LocalToolsService.buildToolDefinitions(
          assistant: localToolsAssistant,
          supportsTools: false,
        );
        final enabled = LocalToolsService.buildToolDefinitions(
          assistant: localToolsAssistant,
          supportsTools: true,
        );

        expect(disabled, isEmpty);
        expect(unsupported, isEmpty);
        expect(enabled.map((tool) => tool['function']['name']), const [
          LocalToolNames.timeInfo,
          LocalToolNames.clipboard,
          LocalToolNames.textToSpeech,
          LocalToolNames.askUser,
        ]);
        expect(enabled.first['function']['parameters']['properties'], isEmpty);
        expect(
          enabled[1]['function']['parameters']['properties']['action']['enum'],
          const [
            'read',
            'write',
            'describe',
            'read_uri',
            'read_html',
            'read_image',
            'read_file',
          ],
        );
        final ttsParameters = enabled[2]['function']['parameters'];
        expect(ttsParameters['required'], const ['text']);
        expect(ttsParameters['properties']['text']['type'], 'string');
        final askUserParameters = enabled[3]['function']['parameters'];
        expect(askUserParameters['required'], const ['questions']);
        final questionSchema =
            askUserParameters['properties']['questions']['items'];
        expect(questionSchema['required'], const ['id', 'question']);
        expect(questionSchema['properties']['type']['enum'], const [
          'single',
          'multi',
        ]);
        expect(
          questionSchema['properties']['options']['items']['type'],
          'string',
        );
      },
    );

    test('text to speech call starts playback and returns success', () async {
      final spokenTexts = <String>[];

      final result = await LocalToolsService.tryHandleToolCall(
        LocalToolNames.textToSpeech,
        const {'text': 'Read this aloud.'},
        localToolsAssistant,
        onSpeakText: (text) async {
          spokenTexts.add(text);
        },
      );

      expect(spokenTexts, const ['Read this aloud.']);
      expect(result, isNotNull);
      expect(jsonDecode(result!) as Map<String, dynamic>, {'success': true});
    });

    test('text to speech requires non-empty text', () async {
      expect(
        () => LocalToolsService.tryHandleToolCall(
          LocalToolNames.textToSpeech,
          const {},
          localToolsAssistant,
          onSpeakText: (_) async {},
        ),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => LocalToolsService.tryHandleToolCall(
          LocalToolNames.textToSpeech,
          const {'text': '   '},
          localToolsAssistant,
          onSpeakText: (_) async {},
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test(
      'time info call returns local date, weekday, time, timezone fields',
      () async {
        final result = await LocalToolsService.tryHandleToolCall(
          LocalToolNames.timeInfo,
          const {},
          localToolsAssistant,
        );

        expect(result, isNotNull);
        final payload = jsonDecode(result!) as Map<String, dynamic>;
        expect(payload['year'], isA<int>());
        expect(payload['month'], isA<int>());
        expect(payload['day'], isA<int>());
        expect(payload['weekday'], isA<String>());
        expect(payload['weekday_en'], isA<String>());
        expect(payload['weekday_index'], inInclusiveRange(1, 7));
        expect(payload['date'], isA<String>());
        expect(payload['time'], isA<String>());
        expect(payload['datetime'], isA<String>());
        expect(payload['timezone'], isA<String>());
        expect(payload['utc_offset'], isA<String>());
        expect(payload['timestamp_ms'], isA<int>());
      },
    );

    test(
      'clipboard read returns plain text from the device clipboard',
      () async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method == 'Clipboard.getData') {
                return const <String, dynamic>{'text': 'clipboard text'};
              }
              fail('Unexpected platform call: ${call.method}');
            });

        final result = await LocalToolsService.tryHandleToolCall(
          LocalToolNames.clipboard,
          const {'action': 'read'},
          localToolsAssistant,
        );

        expect(result, isNotNull);
        expect(jsonDecode(result!) as Map<String, dynamic>, {
          'text': 'clipboard text',
        });
      },
    );

    test('clipboard write updates the device clipboard', () async {
      String? writtenText;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              writtenText =
                  (call.arguments as Map<Object?, Object?>)['text'] as String?;
              return null;
            }
            fail('Unexpected platform call: ${call.method}');
          });

      final result = await LocalToolsService.tryHandleToolCall(
        LocalToolNames.clipboard,
        const {'action': 'write', 'text': 'next clipboard'},
        localToolsAssistant,
      );

      expect(writtenText, 'next clipboard');
      expect(result, isNotNull);
      expect(jsonDecode(result!) as Map<String, dynamic>, {
        'success': true,
        'text': 'next clipboard',
      });
    });

    test('clipboard write requires text', () async {
      expect(
        () => LocalToolsService.tryHandleToolCall(
          LocalToolNames.clipboard,
          const {'action': 'write'},
          localToolsAssistant,
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('clipboard unknown action still throws ArgumentError', () async {
      expect(
        () => LocalToolsService.tryHandleToolCall(
          LocalToolNames.clipboard,
          const {'action': 'delete'},
          localToolsAssistant,
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test(
      'clipboard describe returns mime types and kinds without content',
      () async {
        const channel = MethodChannel(ClipboardNativeChannel.channelName);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'describe') {
            return const {
              'mimeTypes': [
                'text/plain',
                'text/html; charset=utf-8',
                'image/png',
              ],
            };
          }
          fail('Unexpected platform call: ${call.method}');
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

        final result = await LocalToolsService.tryHandleToolCall(
          LocalToolNames.clipboard,
          const {'action': 'describe'},
          localToolsAssistant,
        );

        expect(result, isNotNull);
        final payload = jsonDecode(result!) as Map<String, dynamic>;
        expect(payload, {
          'mimeTypes': ['text/plain', 'text/html; charset=utf-8', 'image/png'],
          'kinds': ['text', 'html', 'image'],
        });
        expect(payload.containsKey('degradation'), isFalse);
        expect(payload.containsKey('content'), isFalse);
      },
    );

    test(
      'clipboard describe includes degradation when the channel is unavailable',
      () async {
        const channel = MethodChannel(ClipboardNativeChannel.channelName);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, null);
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

        final result = await LocalToolsService.tryHandleToolCall(
          LocalToolNames.clipboard,
          const {'action': 'describe'},
          localToolsAssistant,
        );

        final payload = jsonDecode(result!) as Map<String, dynamic>;
        expect(payload['mimeTypes'], isEmpty);
        expect(payload['kinds'], isEmpty);
        final degradation = payload['degradation'] as Map<String, dynamic>;
        expect(degradation['supported'], isFalse);
        expect(degradation['code'], 'native_channel_unavailable');
      },
    );

    test('clipboard read redacts sensitive text and reports cleanup', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.getData') {
              return const <String, dynamic>{'text': 'password=fakeSecret123'};
            }
            fail('Unexpected platform call: ${call.method}');
          });

      final result = await LocalToolsService.tryHandleToolCall(
        LocalToolNames.clipboard,
        const {'action': 'read'},
        localToolsAssistant,
      );

      expect(result, isNot(contains('fakeSecret123')));
      expect(jsonDecode(result!) as Map<String, dynamic>, {
        'text': 'password=[redacted]',
        'cleanup': {
          'action': 'redactSensitiveText',
          'reason': 'sensitive_text_detected',
        },
      });
    });

    test('clipboard read_uri and read_html redact sensitive values '
        'and report cleanup', () async {
      const channel = MethodChannel(ClipboardNativeChannel.channelName);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'readUri':
            return 'https://fakeuser:fakePass123@example.com/page';
          case 'readHtml':
            return '<p>Authorization: Bearer fakeToken123456</p>';
          default:
            fail('Unexpected platform call: ${call.method}');
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final uriResult = await LocalToolsService.tryHandleToolCall(
        LocalToolNames.clipboard,
        const {'action': 'read_uri'},
        localToolsAssistant,
      );
      expect(uriResult, isNot(contains('fakePass123')));
      final uriPayload = jsonDecode(uriResult!) as Map<String, dynamic>;
      expect(uriPayload['kind'], 'uri');
      expect(uriPayload['value'], '[redacted]example.com/page');
      expect(uriPayload['cleanup'], {
        'action': 'redactSensitiveText',
        'reason': 'sensitive_text_detected',
      });

      final htmlResult = await LocalToolsService.tryHandleToolCall(
        LocalToolNames.clipboard,
        const {'action': 'read_html'},
        localToolsAssistant,
      );
      expect(htmlResult, isNot(contains('fakeToken123456')));
      final htmlPayload = jsonDecode(htmlResult!) as Map<String, dynamic>;
      expect(htmlPayload['kind'], 'html');
      expect(htmlPayload['value'], '<p>Authorization: [redacted]</p>');
      expect(htmlPayload['cleanup'], {
        'action': 'redactSensitiveText',
        'reason': 'sensitive_text_detected',
      });
    });

    test(
      'clipboard read_uri and read_html shape kind, value and decision',
      () async {
        const channel = MethodChannel(ClipboardNativeChannel.channelName);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'readUri':
              return 'https://example.com/page';
            case 'readHtml':
              return '<p>hello</p>';
            default:
              fail('Unexpected platform call: ${call.method}');
          }
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

        final uriResult = await LocalToolsService.tryHandleToolCall(
          LocalToolNames.clipboard,
          const {'action': 'read_uri'},
          localToolsAssistant,
        );
        final uriPayload = jsonDecode(uriResult!) as Map<String, dynamic>;
        expect(uriPayload['kind'], 'uri');
        expect(uriPayload['value'], 'https://example.com/page');
        expect(uriPayload['decision'], {
          'kind': 'uri',
          'admission': 'allowed',
          'allowed': true,
          'reason': 'allowed',
        });
        expect(uriPayload.containsKey('degradation'), isFalse);
        expect(uriPayload.containsKey('content'), isFalse);
        expect(uriPayload.containsKey('cleanup'), isFalse);

        final htmlResult = await LocalToolsService.tryHandleToolCall(
          LocalToolNames.clipboard,
          const {'action': 'read_html'},
          localToolsAssistant,
        );
        final htmlPayload = jsonDecode(htmlResult!) as Map<String, dynamic>;
        expect(htmlPayload['kind'], 'html');
        expect(htmlPayload['value'], '<p>hello</p>');
        expect(htmlPayload['decision'], {
          'kind': 'html',
          'admission': 'allowed',
          'allowed': true,
          'reason': 'allowed',
        });
        expect(htmlPayload.containsKey('degradation'), isFalse);
        expect(htmlPayload.containsKey('content'), isFalse);
        expect(htmlPayload.containsKey('cleanup'), isFalse);
      },
    );

    test(
      'clipboard read_uri and read_html include degradation when the channel fails',
      () async {
        const channel = MethodChannel(ClipboardNativeChannel.channelName);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          throw MissingPluginException('not registered');
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

        final uriResult = await LocalToolsService.tryHandleToolCall(
          LocalToolNames.clipboard,
          const {'action': 'read_uri'},
          localToolsAssistant,
        );
        final uriPayload = jsonDecode(uriResult!) as Map<String, dynamic>;
        expect(uriPayload['kind'], 'uri');
        expect(uriPayload['value'], isNull);
        expect(
          (uriPayload['decision'] as Map<String, dynamic>)['allowed'],
          isTrue,
        );
        final uriDegradation =
            uriPayload['degradation'] as Map<String, dynamic>;
        expect(uriDegradation['supported'], isFalse);
        expect(uriDegradation['code'], 'native_channel_unavailable');

        final htmlResult = await LocalToolsService.tryHandleToolCall(
          LocalToolNames.clipboard,
          const {'action': 'read_html'},
          localToolsAssistant,
        );
        final htmlPayload = jsonDecode(htmlResult!) as Map<String, dynamic>;
        expect(htmlPayload['kind'], 'html');
        expect(htmlPayload['value'], isNull);
        expect(
          (htmlPayload['degradation'] as Map<String, dynamic>)['code'],
          'native_channel_unavailable',
        );
      },
    );

    test(
      'clipboard read_image and read_file return authorization-required without reading content',
      () async {
        const channel = MethodChannel(ClipboardNativeChannel.channelName);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        var nativeCalls = 0;
        messenger.setMockMethodCallHandler(channel, (call) async {
          nativeCalls++;
          fail('Native channel should not be called: ${call.method}');
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        final imageResult = await LocalToolsService.tryHandleToolCall(
          LocalToolNames.clipboard,
          const {'action': 'read_image'},
          localToolsAssistant,
        );
        final imagePayload = jsonDecode(imageResult!) as Map<String, dynamic>;
        expect(imagePayload['error'], 'authorization_required');
        expect(imagePayload['kind'], 'image');
        final imageDecision = imagePayload['decision'] as Map<String, dynamic>;
        expect(imageDecision['kind'], 'image');
        expect(imageDecision['admission'], 'authorizationRequired');
        expect(imageDecision['allowed'], isFalse);
        expect(imagePayload.containsKey('value'), isFalse);
        expect(imagePayload.containsKey('content'), isFalse);

        final fileResult = await LocalToolsService.tryHandleToolCall(
          LocalToolNames.clipboard,
          const {'action': 'read_file'},
          localToolsAssistant,
        );
        final filePayload = jsonDecode(fileResult!) as Map<String, dynamic>;
        expect(filePayload['error'], 'authorization_required');
        expect(filePayload['kind'], 'file');
        final fileDecision = filePayload['decision'] as Map<String, dynamic>;
        expect(fileDecision['kind'], 'file');
        expect(fileDecision['admission'], 'unsupported');
        expect(fileDecision['allowed'], isFalse);
        expect(fileDecision['reason'], 'unsupported_platform');
        expect(filePayload.containsKey('value'), isFalse);
        expect(filePayload.containsKey('content'), isFalse);
        expect(nativeCalls, 0);
      },
    );

    test(
      'clipboard definition describes visible authorization and bounded content',
      () {
        final definition = LocalToolsService.definitionFor(
          LocalToolNames.clipboard,
        );
        final description =
            (definition['function'] as Map)['description'] as String;
        expect(description, contains('visible per-call user authorization'));
        expect(description, contains('up to 4 MiB'));
        expect(description, contains('base64'));
        expect(description, contains('redacted'));
        expect(description, contains('never return the URI'));
      },
    );

    test(
      'authorized clipboard read_image and read_file return metadata only without content',
      () async {
        const channel = MethodChannel(ClipboardNativeChannel.channelName);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'readImageContent':
              return const <String, Object?>{
                'mimeType': 'image/png',
                'size': 2048,
                'width': 640,
                'height': 480,
              };
            case 'readFileContent':
              return const <String, Object?>{
                'mimeType': 'application/pdf',
                'size': 4096,
                'displayName': 'report.pdf',
              };
            default:
              fail('Unexpected platform call: ${call.method}');
          }
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        final imageResult = await LocalToolsService.tryHandleToolCall(
          LocalToolNames.clipboard,
          const {'action': 'read_image'},
          localToolsAssistant,
          clipboardAuthorized: true,
        );
        final imagePayload = jsonDecode(imageResult!) as Map<String, dynamic>;
        expect(imagePayload, {
          'kind': 'image',
          'metadata': {
            'mimeType': 'image/png',
            'size': 2048,
            'width': 640,
            'height': 480,
          },
          'decision': {
            'kind': 'image',
            'admission': 'allowed',
            'allowed': true,
            'reason': 'allowed',
          },
        });
        expect(imagePayload.containsKey('degradation'), isFalse);
        expect(imagePayload.containsKey('content'), isFalse);
        expect(imagePayload.containsKey('value'), isFalse);
        expect(imagePayload.containsKey('uri'), isFalse);

        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        final fileResult = await LocalToolsService.tryHandleToolCall(
          LocalToolNames.clipboard,
          const {'action': 'read_file'},
          localToolsAssistant,
          clipboardAuthorized: true,
        );
        final filePayload = jsonDecode(fileResult!) as Map<String, dynamic>;
        expect(filePayload, {
          'kind': 'file',
          'metadata': {
            'mimeType': 'application/pdf',
            'size': 4096,
            'displayName': 'report.pdf',
          },
          'decision': {
            'kind': 'file',
            'admission': 'allowed',
            'allowed': true,
            'reason': 'allowed',
          },
        });
        expect(filePayload.containsKey('degradation'), isFalse);
        expect(filePayload.containsKey('content'), isFalse);
        expect(filePayload.containsKey('value'), isFalse);
        expect(filePayload.containsKey('uri'), isFalse);
      },
    );

    test(
      'authorized clipboard read_image returns base64 content and size',
      () async {
        const channel = MethodChannel(ClipboardNativeChannel.channelName);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final bytes = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]);
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method != 'readImageContent') {
            fail('Unexpected platform call: ${call.method}');
          }
          return <String, Object?>{
            'mimeType': 'image/png',
            'size': bytes.length,
            'width': 640,
            'height': 480,
            'bytes': bytes,
            'uri': 'content://secret/image',
          };
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        final result = await LocalToolsService.tryHandleToolCall(
          LocalToolNames.clipboard,
          const {'action': 'read_image'},
          localToolsAssistant,
          clipboardAuthorized: true,
        );
        final payload = jsonDecode(result!) as Map<String, dynamic>;
        expect(payload['kind'], 'image');
        expect(payload['metadata'], {
          'mimeType': 'image/png',
          'size': bytes.length,
          'width': 640,
          'height': 480,
        });
        expect(payload['decision'], {
          'kind': 'image',
          'admission': 'allowed',
          'allowed': true,
          'reason': 'allowed',
        });
        expect(payload['contentBase64'], base64Encode(bytes));
        expect(base64Decode(payload['contentBase64'] as String), bytes);
        expect(payload['sizeBytes'], bytes.length);
        expect(payload.containsKey('cleanup'), isFalse);
        expect(payload.containsKey('uri'), isFalse);
      },
    );

    test(
      'authorized clipboard read_file redacts credential-shaped text content',
      () async {
        const channel = MethodChannel(ClipboardNativeChannel.channelName);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final bytes = Uint8List.fromList(
          utf8.encode('api_key=fakeSecret123456\nnext line'),
        );
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method != 'readFileContent') {
            fail('Unexpected platform call: ${call.method}');
          }
          return <String, Object?>{
            'mimeType': 'text/plain; charset=utf-8',
            'size': bytes.length,
            'displayName': 'notes.txt',
            'bytes': bytes,
          };
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        final result = await LocalToolsService.tryHandleToolCall(
          LocalToolNames.clipboard,
          const {'action': 'read_file'},
          localToolsAssistant,
          clipboardAuthorized: true,
        );
        expect(result, isNot(contains('fakeSecret123456')));
        final payload = jsonDecode(result!) as Map<String, dynamic>;
        expect(payload['kind'], 'file');
        expect(payload['metadata'], {
          'mimeType': 'text/plain; charset=utf-8',
          'size': bytes.length,
          'displayName': 'notes.txt',
        });
        expect(payload['text'], 'api_key=[redacted]\nnext line');
        expect(payload['cleanup'], {
          'action': 'redactSensitiveText',
          'reason': 'sensitive_text_detected',
        });
        expect(payload['sizeBytes'], bytes.length);
        expect(payload.containsKey('contentBase64'), isFalse);
      },
    );

    test(
      'authorized clipboard read_file returns clean text content without cleanup',
      () async {
        const channel = MethodChannel(ClipboardNativeChannel.channelName);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final bytes = Uint8List.fromList(utf8.encode('plain notes'));
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method != 'readFileContent') {
            fail('Unexpected platform call: ${call.method}');
          }
          return <String, Object?>{
            'mimeType': 'text/plain',
            'size': bytes.length,
            'displayName': 'notes.txt',
            'bytes': bytes,
          };
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        final result = await LocalToolsService.tryHandleToolCall(
          LocalToolNames.clipboard,
          const {'action': 'read_file'},
          localToolsAssistant,
          clipboardAuthorized: true,
        );
        final payload = jsonDecode(result!) as Map<String, dynamic>;
        expect(payload['kind'], 'file');
        expect(payload['text'], 'plain notes');
        expect(payload['sizeBytes'], bytes.length);
        expect(payload.containsKey('cleanup'), isFalse);
        expect(payload.containsKey('contentBase64'), isFalse);
      },
    );

    test(
      'authorized clipboard read_file returns base64 for binary MIME types',
      () async {
        const channel = MethodChannel(ClipboardNativeChannel.channelName);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final bytes = Uint8List.fromList([37, 80, 68, 70, 1, 2, 3]);
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method != 'readFileContent') {
            fail('Unexpected platform call: ${call.method}');
          }
          return <String, Object?>{
            'mimeType': 'application/pdf',
            'size': bytes.length,
            'displayName': 'report.pdf',
            'bytes': bytes,
          };
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        final result = await LocalToolsService.tryHandleToolCall(
          LocalToolNames.clipboard,
          const {'action': 'read_file'},
          localToolsAssistant,
          clipboardAuthorized: true,
        );
        final payload = jsonDecode(result!) as Map<String, dynamic>;
        expect(payload['kind'], 'file');
        expect(payload['contentBase64'], base64Encode(bytes));
        expect(payload['sizeBytes'], bytes.length);
        expect(payload.containsKey('text'), isFalse);
      },
    );

    test(
      'authorized clipboard content read reports tooLarge without content',
      () async {
        const channel = MethodChannel(ClipboardNativeChannel.channelName);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method != 'readImageContent') {
            fail('Unexpected platform call: ${call.method}');
          }
          return const <String, Object?>{
            'mimeType': 'image/png',
            'size': 5000000,
            'width': 640,
            'height': 480,
            'tooLarge': true,
          };
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        final result = await LocalToolsService.tryHandleToolCall(
          LocalToolNames.clipboard,
          const {'action': 'read_image'},
          localToolsAssistant,
          clipboardAuthorized: true,
        );
        final payload = jsonDecode(result!) as Map<String, dynamic>;
        expect(payload['kind'], 'image');
        expect(payload['metadata'], {
          'mimeType': 'image/png',
          'size': 5000000,
          'width': 640,
          'height': 480,
        });
        expect(payload['contentOmitted'], 'too_large');
        expect(payload['sizeBytes'], 5000000);
        expect(payload.containsKey('contentBase64'), isFalse);
        expect(payload.containsKey('text'), isFalse);
      },
    );

    test(
      'Dart side over-cap clipboard bytes are omitted as too large',
      () async {
        const channel = MethodChannel(ClipboardNativeChannel.channelName);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final oversized = Uint8List(ClipboardNativeChannel.maxContentBytes + 1);
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method != 'readImageContent') {
            fail('Unexpected platform call: ${call.method}');
          }
          return <String, Object?>{
            'mimeType': 'image/png',
            'size': oversized.length,
            'width': 640,
            'height': 480,
            'bytes': oversized,
          };
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        final result = await LocalToolsService.tryHandleToolCall(
          LocalToolNames.clipboard,
          const {'action': 'read_image'},
          localToolsAssistant,
          clipboardAuthorized: true,
        );
        expect(result!.length, lessThan(1000));
        final payload = jsonDecode(result) as Map<String, dynamic>;
        expect(payload['contentOmitted'], 'too_large');
        expect(payload['sizeBytes'], oversized.length);
        expect(payload.containsKey('contentBase64'), isFalse);
      },
    );

    test(
      'authorized clipboard metadata read includes degradation when channel fails',
      () async {
        const channel = MethodChannel(ClipboardNativeChannel.channelName);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          throw MissingPluginException('not registered');
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        final result = await LocalToolsService.tryHandleToolCall(
          LocalToolNames.clipboard,
          const {'action': 'read_image'},
          localToolsAssistant,
          clipboardAuthorized: true,
        );
        final payload = jsonDecode(result!) as Map<String, dynamic>;
        expect(payload['kind'], 'image');
        expect(payload['metadata'], isNull);
        expect(
          (payload['decision'] as Map<String, dynamic>)['allowed'],
          isTrue,
        );
        final degradation = payload['degradation'] as Map<String, dynamic>;
        expect(degradation['supported'], isFalse);
        expect(degradation['code'], 'native_channel_unavailable');
        expect(payload.containsKey('content'), isFalse);
        expect(payload.containsKey('value'), isFalse);
      },
    );

    test(
      'clipboard read_file reports honest authorization decision on desktop',
      () async {
        const channel = MethodChannel(ClipboardNativeChannel.channelName);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          fail('Native channel should not be called: ${call.method}');
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        final result = await LocalToolsService.tryHandleToolCall(
          LocalToolNames.clipboard,
          const {'action': 'read_file'},
          localToolsAssistant,
        );
        final payload = jsonDecode(result!) as Map<String, dynamic>;
        expect(payload['error'], 'authorization_required');
        expect(payload['kind'], 'file');
        final decision = payload['decision'] as Map<String, dynamic>;
        expect(decision['admission'], 'authorizationRequired');
        expect(decision['reason'], 'authorization_required');
        expect(payload.containsKey('value'), isFalse);
        expect(payload.containsKey('content'), isFalse);
      },
    );

    test('Android exposes location while other iOS tools stay gated', () {
      const iosAssistant = Assistant(
        id: 'a1',
        name: 'Assistant',
        localToolIds: [
          LocalToolNames.currentLocation,
          LocalToolNames.weather,
          LocalToolNames.healthSummary,
          LocalToolNames.remindersQuery,
          LocalToolNames.remindersCreate,
          LocalToolNames.remindersComplete,
        ],
      );

      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      expect(
        LocalToolsService.buildToolDefinitions(
          assistant: iosAssistant,
          supportsTools: true,
        ).map((tool) => tool['function']['name']),
        [LocalToolNames.currentLocation],
      );

      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      DeviceLocalTools.debugSetWeatherKitAvailable(true);
      DeviceLocalTools.debugSetHealthDataAvailable(true);
      final enabled = LocalToolsService.buildToolDefinitions(
        assistant: iosAssistant,
        supportsTools: true,
      );
      expect(enabled.map((tool) => tool['function']['name']), [
        LocalToolNames.currentLocation,
        LocalToolNames.weather,
        LocalToolNames.healthSummary,
        LocalToolNames.remindersQuery,
        LocalToolNames.remindersCreate,
        LocalToolNames.remindersComplete,
      ]);
    });

    test('location is unavailable on desktop platforms', () {
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      for (final platform in [
        TargetPlatform.macOS,
        TargetPlatform.windows,
        TargetPlatform.linux,
      ]) {
        debugDefaultTargetPlatformOverride = platform;
        expect(
          LocalToolsService.isAvailableOnThisPlatform(
            LocalToolNames.currentLocation,
          ),
          isFalse,
        );
      }
    });

    test(
      'Android location permissions and calls use the native channel',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        const channel = MethodChannel('app.device_tools');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        addTearDown(() {
          debugDefaultTargetPlatformOverride = null;
          messenger.setMockMethodCallHandler(channel, null);
        });
        var granted = false;
        final calls = <String>[];
        const payload = '{"latitude":31.2,"longitude":121.5,"accuracy_m":100}';
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          switch (call.method) {
            case 'hasLocationPermission':
              return granted;
            case 'requestLocationPermission':
              granted = true;
              return true;
            case 'getCurrentLocation':
              expect(jsonDecode(call.arguments as String), isEmpty);
              return payload;
            default:
              fail('Unexpected platform call: ${call.method}');
          }
        });

        expect(await DeviceLocalTools.hasLocationPermission(), isFalse);
        expect(await DeviceLocalTools.requestLocationPermission(), isTrue);
        expect(await DeviceLocalTools.hasLocationPermission(), isTrue);
        const assistant = Assistant(
          id: 'a1',
          name: 'Assistant',
          localToolIds: [LocalToolNames.currentLocation],
        );
        expect(
          await LocalToolsService.tryHandleToolCall(
            LocalToolNames.currentLocation,
            {},
            assistant,
          ),
          payload,
        );
        expect(calls, [
          'hasLocationPermission',
          'requestLocationPermission',
          'hasLocationPermission',
          'getCurrentLocation',
        ]);
        calls.clear();
        expect(
          await LocalToolsService.tryHandleToolCall(
            LocalToolNames.currentLocation,
            {},
            const Assistant(id: 'disabled', name: 'Disabled'),
          ),
          isNull,
        );
        expect(calls, isEmpty);
      },
    );

    test(
      'Android permanent denial reaches the UI and settings can open',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        const channel = MethodChannel('app.device_tools');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        addTearDown(() {
          debugDefaultTargetPlatformOverride = null;
          messenger.setMockMethodCallHandler(channel, null);
        });
        final calls = <String>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          if (call.method == 'requestLocationPermission') {
            throw PlatformException(
              code: DeviceLocalTools.locationPermissionPermanentlyDenied,
            );
          }
          return null;
        });

        await expectLater(
          DeviceLocalTools.requestLocationPermission(),
          throwsA(
            isA<PlatformException>().having(
              (error) => error.code,
              'code',
              DeviceLocalTools.locationPermissionPermanentlyDenied,
            ),
          ),
        );
        expect(calls, ['requestLocationPermission']);
        await DeviceLocalTools.openAppSettings();
        expect(calls, ['requestLocationPermission', 'openAppSettings']);
      },
    );

    test('Android location preserves native permission errors', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      const channel = MethodChannel('app.device_tools');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        messenger.setMockMethodCallHandler(channel, null);
      });
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'requestLocationPermission') return false;
        return '{"error":"NO_PERMISSION","message":"Location permission is not granted."}';
      });
      expect(await DeviceLocalTools.requestLocationPermission(), isFalse);
      final result = await LocalToolsService.tryHandleToolCall(
        LocalToolNames.currentLocation,
        {},
        const Assistant(
          id: 'a1',
          name: 'Assistant',
          localToolIds: [LocalToolNames.currentLocation],
        ),
      );
      expect(jsonDecode(result!)['error'], 'NO_PERMISSION');
    });

    test('weather tool is hidden until WeatherKit is available', () {
      const iosAssistant = Assistant(
        id: 'a1',
        name: 'Assistant',
        localToolIds: [LocalToolNames.weather],
      );

      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      expect(DeviceLocalTools.weatherSupported, isFalse);
      expect(
        LocalToolsService.buildToolDefinitions(
          assistant: iosAssistant,
          supportsTools: true,
        ),
        isEmpty,
      );

      DeviceLocalTools.debugSetWeatherKitAvailable(false);
      expect(DeviceLocalTools.weatherSupported, isFalse);
      expect(
        LocalToolsService.buildToolDefinitions(
          assistant: iosAssistant,
          supportsTools: true,
        ),
        isEmpty,
      );

      DeviceLocalTools.debugSetWeatherKitAvailable(true);
      expect(DeviceLocalTools.weatherSupported, isTrue);
      expect(
        LocalToolsService.buildToolDefinitions(
          assistant: iosAssistant,
          supportsTools: true,
        ).map((tool) => tool['function']['name']),
        [LocalToolNames.weather],
      );
    });

    test('health tool is hidden until HealthKit is available', () {
      const iosAssistant = Assistant(
        id: 'a1',
        name: 'Assistant',
        localToolIds: [LocalToolNames.healthSummary],
      );

      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      expect(DeviceLocalTools.healthSupported, isFalse);
      expect(
        LocalToolsService.buildToolDefinitions(
          assistant: iosAssistant,
          supportsTools: true,
        ),
        isEmpty,
      );

      DeviceLocalTools.debugSetHealthDataAvailable(false);
      expect(DeviceLocalTools.healthSupported, isFalse);
      expect(
        LocalToolsService.buildToolDefinitions(
          assistant: iosAssistant,
          supportsTools: true,
        ),
        isEmpty,
      );

      DeviceLocalTools.debugSetHealthDataAvailable(true);
      expect(DeviceLocalTools.healthSupported, isTrue);
      expect(
        LocalToolsService.buildToolDefinitions(
          assistant: iosAssistant,
          supportsTools: true,
        ).map((tool) => tool['function']['name']),
        [LocalToolNames.healthSummary],
      );
    });

    test(
      'prefetchIosCapabilities caches WeatherKit and HealthKit availability',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        const channel = MethodChannel('app.device_tools');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              if (call.method == 'isWeatherKitAvailable') return true;
              if (call.method == 'isHealthDataAvailable') return true;
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });

        expect(DeviceLocalTools.weatherSupported, isFalse);
        expect(DeviceLocalTools.healthSupported, isFalse);
        expect(await DeviceLocalTools.prefetchIosCapabilities(), isTrue);
        expect(DeviceLocalTools.weatherSupported, isTrue);
        expect(DeviceLocalTools.healthSupported, isTrue);
        expect(await DeviceLocalTools.prefetchIosCapabilities(), isTrue);
      },
    );

    test(
      'health tool call returns error when HealthKit is unavailable',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        DeviceLocalTools.debugSetHealthDataAvailable(false);

        final result = await LocalToolsService.tryHandleToolCall(
          LocalToolNames.healthSummary,
          const {},
          const Assistant(
            id: 'a1',
            name: 'Assistant',
            localToolIds: [LocalToolNames.healthSummary],
          ),
        );

        expect(result, isNotNull);
        expect(jsonDecode(result!) as Map<String, dynamic>, {
          'error': 'unsupported_os',
          'message': 'Health data is not available on this device.',
        });
      },
    );

    test('health tool description lists only selected metrics', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      DeviceLocalTools.debugSetHealthDataAvailable(true);

      final tools = LocalToolsService.buildToolDefinitions(
        assistant: const Assistant(
          id: 'a1',
          name: 'Assistant',
          localToolIds: [LocalToolNames.healthSummary],
          healthDataTypeIds: [HealthDataTypeIds.steps, HealthDataTypeIds.sleep],
        ),
        supportsTools: true,
      );

      expect(tools, hasLength(1));
      final description = tools.first['function']['description'] as String;
      expect(description, contains('steps'));
      expect(description, contains('sleep stages over the past 24 hours'));
      expect(description, contains('In-bed time is not actual sleep'));
      expect(description, contains('including naps and daytime sleep'));
      expect(description, contains('Missing states are unavailable, not zero'));
      expect(description, isNot(contains('blood glucose')));
      expect(description, isNot(contains('body weight')));
    });

    test(
      'health tool call sends configured types and ignores model args',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        DeviceLocalTools.debugSetHealthDataAvailable(true);

        const channel = MethodChannel('app.device_tools');
        String? capturedArgs;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              if (call.method == 'getHealthSummary') {
                capturedArgs = call.arguments as String?;
                return jsonEncode({'updated_at': 'now'});
              }
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });

        final result = await LocalToolsService.tryHandleToolCall(
          LocalToolNames.healthSummary,
          const {
            'types': [HealthDataTypeIds.bloodGlucose],
          },
          const Assistant(
            id: 'a1',
            name: 'Assistant',
            localToolIds: [LocalToolNames.healthSummary],
            healthDataTypeIds: [
              HealthDataTypeIds.steps,
              HealthDataTypeIds.sleep,
            ],
          ),
        );

        expect(jsonDecode(result!) as Map<String, dynamic>, {
          'updated_at': 'now',
        });
        expect(capturedArgs, isNotNull);
        final payload = jsonDecode(capturedArgs!) as Map<String, dynamic>;
        expect(payload['types'], [
          HealthDataTypeIds.steps,
          HealthDataTypeIds.sleep,
        ]);
        expect(
          payload['types'],
          isNot(contains(HealthDataTypeIds.bloodGlucose)),
        );
      },
    );

    test('menstrual flow reaches native code only when selected', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      DeviceLocalTools.debugSetHealthDataAvailable(true);
      const channel = MethodChannel('app.device_tools');
      final queriedTypes = <List<dynamic>>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'getHealthSummary') {
              final args =
                  jsonDecode(call.arguments as String) as Map<String, dynamic>;
              queriedTypes.add(args['types'] as List<dynamic>);
              return '{}';
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });
      const assistant = Assistant(
        id: 'a1',
        name: 'Assistant',
        localToolIds: [LocalToolNames.healthSummary],
        healthDataTypeIds: [HealthDataTypeIds.steps],
      );
      await LocalToolsService.tryHandleToolCall(
        LocalToolNames.healthSummary,
        const {
          'types': [HealthDataTypeIds.menstrualFlow],
        },
        assistant,
      );
      final selected = assistant.copyWith(
        healthDataTypeIds: [HealthDataTypeIds.menstrualFlow],
      );
      await LocalToolsService.tryHandleToolCall(
        LocalToolNames.healthSummary,
        const {},
        selected,
      );
      expect(queriedTypes, [
        [HealthDataTypeIds.steps],
        [HealthDataTypeIds.menstrualFlow],
      ]);
      final tool = LocalToolsService.buildToolDefinitions(
        assistant: selected,
        supportsTools: true,
      ).single;
      final description = tool['function']['description'] as String;
      expect(description, contains('recorded menstrual flow'));
      expect(description, contains('not predictions'));
      expect(description, contains('90 days'));
    });

    test(
      'enableAll requests HealthKit once for every available type',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        DeviceLocalTools.debugSetHealthDataAvailable(true);

        const channel = MethodChannel('app.device_tools');
        final calls = <MethodCall>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              calls.add(call);
              if (call.method == 'requestHealthPermission') return true;
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });

        const before = Assistant(id: 'a1', name: 'Assistant');
        final next = HealthDataSelection.enableAll(
          before,
          availableIds: DeviceLocalTools.availableHealthTypeIds,
        );
        final types = HealthDataSelection.queryTypes(
          next,
          availableIds: DeviceLocalTools.availableHealthTypeIds,
        );
        expect(types, HealthDataTypeIds.all);
        expect(HealthDataSelection.isMasterEnabled(next), isTrue);

        await DeviceLocalTools.requestHealthPermission(types: types);

        final permissionCalls = calls
            .where((call) => call.method == 'requestHealthPermission')
            .toList();
        expect(permissionCalls, hasLength(1));
        final payload =
            jsonDecode(permissionCalls.single.arguments as String)
                as Map<String, dynamic>;
        expect(payload['types'], HealthDataTypeIds.all);
      },
    );

    test('disabled or unknown local tool calls are not handled', () async {
      expect(
        await LocalToolsService.tryHandleToolCall(
          LocalToolNames.timeInfo,
          const {},
          const Assistant(id: 'a1', name: 'Assistant'),
        ),
        isNull,
      );
      expect(
        await LocalToolsService.tryHandleToolCall(
          'unknown_local_tool',
          const {},
          localToolsAssistant,
        ),
        isNull,
      );
    });
  });
}
