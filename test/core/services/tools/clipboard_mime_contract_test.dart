import 'package:Kelivo/core/services/tools/clipboard_mime_contract.dart';
import 'package:Kelivo/core/services/tools/tool_capability_contract.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const contract = ClipboardMimeContract();

  group('payload classification', () {
    test('classifies supported MIME types and ignores parameters', () {
      expect(contract.classifyMime('text/plain'), ClipboardPayloadKind.text);
      expect(
        contract.classifyMime('text/plain; charset=utf-8'),
        ClipboardPayloadKind.text,
      );
      expect(contract.classifyMime('TEXT/HTML'), ClipboardPayloadKind.html);
      expect(
        contract.classifyMime('application/xhtml+xml'),
        ClipboardPayloadKind.html,
      );
      expect(contract.classifyMime('text/uri-list'), ClipboardPayloadKind.uri);
      expect(contract.classifyMime('text/x-moz-url'), ClipboardPayloadKind.uri);
      expect(contract.classifyMime('image/png'), ClipboardPayloadKind.image);
      expect(
        contract.classifyMime('IMAGE/JPEG; name=a.jpg'),
        ClipboardPayloadKind.image,
      );
      expect(
        contract.classifyMime('application/x-moz-file'),
        ClipboardPayloadKind.file,
      );
      expect(
        contract.classifyMime('application/x-kelivo-file'),
        ClipboardPayloadKind.file,
      );
      expect(contract.classifyMime('application/pdf'), isNull);
      expect(contract.classifyMime('  '), isNull);
    });

    test('classifies URI lists by URI scheme', () {
      expect(
        contract.classifyMime('text/uri-list', uri: 'https://example.com/a'),
        ClipboardPayloadKind.uri,
      );
      expect(
        contract.classifyMime('text/uri-list', uri: 'mailto:user@example.com'),
        ClipboardPayloadKind.uri,
      );
      expect(
        contract.classifyMime('text/uri-list', uri: 'file:///tmp/photo.png'),
        ClipboardPayloadKind.file,
      );
      expect(
        contract.classifyUri('file:///tmp/photo.png'),
        ClipboardPayloadKind.file,
      );
      expect(
        contract.classifyUri('https://example.com'),
        ClipboardPayloadKind.uri,
      );
      expect(contract.classifyUri('/tmp/photo.png'), isNull);
      expect(contract.classifyUri(''), isNull);
    });

    test('classifies multiple formats in order without duplicates', () {
      expect(
        contract.classifyMimeTypes([
          'image/png',
          'text/plain',
          'text/html; charset=utf-8',
          'image/png',
          'application/pdf',
          'text/uri-list',
          'application/x-moz-file',
        ]),
        const [
          ClipboardPayloadKind.image,
          ClipboardPayloadKind.text,
          ClipboardPayloadKind.html,
          ClipboardPayloadKind.uri,
          ClipboardPayloadKind.file,
        ],
      );
    });
  });

  group('platform support matrix', () {
    test('declares text support on every platform', () {
      for (final platform in ToolPlatform.values) {
        final support = contract.supportFor(
          platform,
          ClipboardPayloadKind.text,
        );
        expect(support.canRead, isTrue, reason: platform.name);
        expect(support.canWrite, isTrue, reason: platform.name);
      }
    });

    test(
      'declares file references read-only on desktop and absent elsewhere',
      () {
        for (final platform in [
          ToolPlatform.macos,
          ToolPlatform.windows,
          ToolPlatform.linux,
        ]) {
          final support = contract.supportFor(
            platform,
            ClipboardPayloadKind.file,
          );
          expect(support.canRead, isTrue, reason: platform.name);
          expect(support.canWrite, isFalse, reason: platform.name);
        }
        for (final platform in [
          ToolPlatform.android,
          ToolPlatform.ios,
          ToolPlatform.web,
        ]) {
          final support = contract.supportFor(
            platform,
            ClipboardPayloadKind.file,
          );
          expect(support.canRead, isFalse, reason: platform.name);
          expect(support.canWrite, isFalse, reason: platform.name);
        }
      },
    );

    test('declares image and rich text support on native hosts only', () {
      for (final platform in [
        ToolPlatform.android,
        ToolPlatform.ios,
        ToolPlatform.macos,
        ToolPlatform.windows,
        ToolPlatform.linux,
      ]) {
        for (final kind in [
          ClipboardPayloadKind.html,
          ClipboardPayloadKind.uri,
          ClipboardPayloadKind.image,
        ]) {
          final support = contract.supportFor(platform, kind);
          expect(
            support.canRead,
            isTrue,
            reason: '${platform.name}/${kind.name}',
          );
          expect(
            support.canWrite,
            isTrue,
            reason: '${platform.name}/${kind.name}',
          );
        }
      }
      for (final kind in [
        ClipboardPayloadKind.html,
        ClipboardPayloadKind.uri,
        ClipboardPayloadKind.image,
        ClipboardPayloadKind.file,
      ]) {
        final support = contract.supportFor(ToolPlatform.web, kind);
        expect(support.canRead, isFalse, reason: kind.name);
        expect(support.canWrite, isFalse, reason: kind.name);
      }
    });
  });

  group('read authorization', () {
    test('gates image and file reads only', () {
      expect(
        contract.requiresReadAuthorization(ClipboardPayloadKind.text),
        isFalse,
      );
      expect(
        contract.requiresReadAuthorization(ClipboardPayloadKind.html),
        isFalse,
      );
      expect(
        contract.requiresReadAuthorization(ClipboardPayloadKind.uri),
        isFalse,
      );
      expect(
        contract.requiresReadAuthorization(ClipboardPayloadKind.image),
        isTrue,
      );
      expect(
        contract.requiresReadAuthorization(ClipboardPayloadKind.file),
        isTrue,
      );
    });

    test('allows non-sensitive kinds without authorization', () {
      for (final kind in [
        ClipboardPayloadKind.text,
        ClipboardPayloadKind.html,
        ClipboardPayloadKind.uri,
      ]) {
        final decision = contract.evaluateRead(
          platform: ToolPlatform.android,
          kind: kind,
        );
        expect(decision.admission, ClipboardReadAdmission.allowed);
        expect(decision.allowed, isTrue);
        expect(decision.reason, 'allowed');
      }
    });

    test('requires explicit authorization before reading image or file', () {
      final image = contract.evaluateRead(
        platform: ToolPlatform.macos,
        kind: ClipboardPayloadKind.image,
      );
      expect(image.admission, ClipboardReadAdmission.authorizationRequired);
      expect(image.allowed, isFalse);
      expect(image.reason, 'authorization_required');

      final file = contract.evaluateRead(
        platform: ToolPlatform.windows,
        kind: ClipboardPayloadKind.file,
      );
      expect(file.admission, ClipboardReadAdmission.authorizationRequired);
      expect(file.allowed, isFalse);
      expect(file.reason, 'authorization_required');

      final authorizedImage = contract.evaluateRead(
        platform: ToolPlatform.macos,
        kind: ClipboardPayloadKind.image,
        authorized: true,
      );
      expect(authorizedImage.admission, ClipboardReadAdmission.allowed);
      expect(authorizedImage.allowed, isTrue);
      expect(authorizedImage.reason, 'allowed');
    });

    test('rejects reads unsupported by the platform even when authorized', () {
      final androidFile = contract.evaluateRead(
        platform: ToolPlatform.android,
        kind: ClipboardPayloadKind.file,
        authorized: true,
      );
      expect(androidFile.admission, ClipboardReadAdmission.unsupported);
      expect(androidFile.allowed, isFalse);
      expect(androidFile.reason, 'unsupported_platform');

      final webImage = contract.evaluateRead(
        platform: ToolPlatform.web,
        kind: ClipboardPayloadKind.image,
        authorized: true,
      );
      expect(webImage.admission, ClipboardReadAdmission.unsupported);
      expect(webImage.allowed, isFalse);
    });
  });

  group('sensitive content cleanup', () {
    test('keeps ordinary text, html and uri unchanged', () {
      for (final kind in [
        ClipboardPayloadKind.text,
        ClipboardPayloadKind.html,
        ClipboardPayloadKind.uri,
      ]) {
        final decision = contract.cleanupDecision(
          kind: kind,
          content: 'Hello from https://example.com',
        );
        expect(decision.action, ClipboardCleanupAction.none);
        expect(decision.requiresCleanup, isFalse);
      }
      expect(
        contract.cleanupDecision(kind: ClipboardPayloadKind.text).action,
        ClipboardCleanupAction.none,
      );
      expect(
        contract
            .cleanupDecision(kind: ClipboardPayloadKind.text, content: '')
            .action,
        ClipboardCleanupAction.none,
      );
    });

    test('redacts text, html and uri carrying credentials', () {
      const samples = [
        'password=hunter2',
        'api_key: sk-live-1234567890abcdef',
        'Authorization: Bearer abcdefghijklmnop',
        'token=eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.abcdefghijklmnopqrstuvwxyz',
        'https://user:secret@example.com/path',
        '-----BEGIN PRIVATE KEY-----\nMIIE...\n-----END PRIVATE KEY-----',
        '<p>ghp_1234567890abcdef1234567890</p>',
      ];
      for (final kind in [
        ClipboardPayloadKind.text,
        ClipboardPayloadKind.html,
        ClipboardPayloadKind.uri,
      ]) {
        for (final sample in samples) {
          expect(
            contract.containsSensitiveContent(sample),
            isTrue,
            reason: sample,
          );
          final decision = contract.cleanupDecision(
            kind: kind,
            content: sample,
          );
          expect(
            decision.action,
            ClipboardCleanupAction.redactSensitiveText,
            reason: sample,
          );
          expect(decision.requiresCleanup, isTrue);
        }
      }
    });

    test(
      'redacts each sensitive pattern while preserving surrounding text',
      () {
        const cases = <String, String>{
          'before password=fakeSecret123 after':
              'before password=[redacted] after',
          'before api_key: sk-live-fake1234567890 after':
              'before api_key: [redacted] after',
          'before Authorization: Bearer fakeToken123456 after':
              'before Authorization: [redacted] after',
          'before ghp_1234567890abcdef after': 'before [redacted] after',
          'before eyJabcdefgh.abcdefgh.abcdefgh after':
              'before [redacted] after',
          'before https://fakeuser:fakePass123@example.com/path after':
              'before [redacted]example.com/path after',
          'x -----BEGIN PRIVATE KEY-----\nBODY y': 'x [redacted]',
        };
        for (final entry in cases.entries) {
          expect(
            contract.redactSensitiveContent(entry.key),
            entry.value,
            reason: entry.key,
          );
        }
      },
    );

    test('redacts a full private key block including the base64 body', () {
      const content =
          'before\n'
          '-----BEGIN RSA PRIVATE KEY-----\n'
          'MIIEfakeBodyLineOne\n'
          'MIIEfakeBodyLineTwo==\n'
          '-----END RSA PRIVATE KEY-----\n'
          'after';
      final redacted = contract.redactSensitiveContent(content);
      expect(redacted, 'before\n[redacted]\nafter');
      expect(redacted, isNot(contains('MIIEfakeBody')));
      expect(redacted, isNot(contains('BEGIN RSA PRIVATE KEY')));
      expect(redacted, isNot(contains('END RSA PRIVATE KEY')));
    });

    test('redacts an unterminated private key block to end of content', () {
      const content =
          'before\n'
          '-----BEGIN PRIVATE KEY-----\n'
          'MIIEfakeBodyLineOne\n'
          'MIIEfakeBodyLineTwo==';
      final redacted = contract.redactSensitiveContent(content);
      expect(redacted, 'before\n[redacted]');
      expect(redacted, isNot(contains('MIIEfakeBody')));
    });

    test('leaves non-sensitive text untouched when redacting', () {
      const content = 'Hello https://example.com/path password reset later';
      expect(contract.redactSensitiveContent(content), content);
      expect(contract.redactSensitiveContent(''), '');
    });

    test(
      'requires discarding temporary artifacts for image and file payloads',
      () {
        for (final kind in [
          ClipboardPayloadKind.image,
          ClipboardPayloadKind.file,
        ]) {
          final decision = contract.cleanupDecision(kind: kind);
          expect(
            decision.action,
            ClipboardCleanupAction.discardTemporaryArtifacts,
          );
          expect(decision.reason, 'sensitive_binary_payload');
          expect(decision.requiresCleanup, isTrue);
        }
      },
    );
  });

  group('unsupported format degradation', () {
    test('reports supported formats without degradation', () {
      final result = contract.degradeUnsupportedFormat(
        platform: ToolPlatform.linux,
        format: 'text/plain; charset=utf-8',
      );
      expect(result.supported, isTrue);
      expect(result.code, 'supported');
      expect(result.requestedKind, ClipboardPayloadKind.text);
      expect(result.fallbackKind, isNull);
      expect(result.degradedToFallback, isFalse);
      expect(result.rejected, isFalse);
    });

    test(
      'degrades unsupported formats to the safest readable representation',
      () {
        final result = contract.degradeUnsupportedFormat(
          platform: ToolPlatform.android,
          format: 'application/pdf',
          availableFormats: const [
            'image/png',
            'text/plain',
            'application/x-moz-file',
          ],
        );
        expect(result.supported, isFalse);
        expect(result.code, 'unsupported_format');
        expect(result.requestedKind, isNull);
        expect(result.fallbackKind, ClipboardPayloadKind.text);
        expect(result.degradedToFallback, isTrue);
        expect(result.rejected, isFalse);
        expect(result.message, contains('degrade to text'));
      },
    );

    test('degrades a recognized platform-unsupported kind to text', () {
      final webImage = contract.degradeUnsupportedFormat(
        platform: ToolPlatform.web,
        format: 'image/png',
        availableFormats: const ['text/plain'],
      );
      expect(webImage.requestedKind, ClipboardPayloadKind.image);
      expect(webImage.supported, isFalse);
      expect(webImage.fallbackKind, ClipboardPayloadKind.text);
      expect(webImage.degradedToFallback, isTrue);

      final androidFile = contract.degradeUnsupportedFormat(
        platform: ToolPlatform.android,
        format: 'application/x-moz-file',
        availableFormats: const ['text/plain'],
      );
      expect(androidFile.requestedKind, ClipboardPayloadKind.file);
      expect(androidFile.fallbackKind, ClipboardPayloadKind.text);
    });

    test('rejects with a structured result when no fallback is readable', () {
      final result = contract.degradeUnsupportedFormat(
        platform: ToolPlatform.web,
        format: 'image/png',
        availableFormats: const [
          'image/png',
          'application/pdf',
          'application/x-moz-file',
        ],
      );
      expect(result.supported, isFalse);
      expect(result.code, 'unsupported_format');
      expect(result.requestedKind, ClipboardPayloadKind.image);
      expect(result.fallbackKind, isNull);
      expect(result.degradedToFallback, isFalse);
      expect(result.rejected, isTrue);
      expect(result.message, contains('unsupported'));
      expect(result.toJson(), {
        'requestedKind': 'image',
        'supported': false,
        'code': 'unsupported_format',
        'message': result.message,
      });
    });
  });
}
