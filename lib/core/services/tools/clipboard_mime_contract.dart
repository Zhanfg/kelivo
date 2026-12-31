/// Pure-Dart clipboard capability and MIME contract for `clipboard_tool` (#85).
///
/// This layer performs no platform I/O and does not change the existing
/// plain-text read/write path. TODO(#85): wire into
/// `LocalToolsService._handleClipboardTool` and `_clipboardDefinition` once
/// visible authorization UI and native image/file channels are available.
library;

import 'tool_capability_contract.dart' show ToolPlatform;

/// Clipboard payload classes understood by the multi-MIME contract.
enum ClipboardPayloadKind { text, html, uri, image, file }

/// Read and write availability for one payload kind on one platform.
final class ClipboardFormatSupport {
  const ClipboardFormatSupport({required this.canRead, required this.canWrite});

  static const none = ClipboardFormatSupport(canRead: false, canWrite: false);
  static const readOnly = ClipboardFormatSupport(
    canRead: true,
    canWrite: false,
  );
  static const writeOnly = ClipboardFormatSupport(
    canRead: false,
    canWrite: true,
  );
  static const readWrite = ClipboardFormatSupport(
    canRead: true,
    canWrite: true,
  );

  final bool canRead;
  final bool canWrite;
}

/// Outcome of checking platform support and authorization for one read.
enum ClipboardReadAdmission { allowed, authorizationRequired, unsupported }

final class ClipboardReadDecision {
  const ClipboardReadDecision({
    required this.kind,
    required this.admission,
    required this.reason,
  });

  final ClipboardPayloadKind kind;
  final ClipboardReadAdmission admission;
  final String reason;

  bool get allowed => admission == ClipboardReadAdmission.allowed;

  Map<String, Object> toJson() => {
    'kind': kind.name,
    'admission': admission.name,
    'allowed': allowed,
    'reason': reason,
  };
}

/// Cleanup required before clipboard content is returned to the model.
enum ClipboardCleanupAction {
  none,
  redactSensitiveText,
  discardTemporaryArtifacts,
}

final class ClipboardCleanupDecision {
  const ClipboardCleanupDecision(this.action, this.reason);

  static const keep = ClipboardCleanupDecision(
    ClipboardCleanupAction.none,
    'no_sensitive_content',
  );

  final ClipboardCleanupAction action;
  final String reason;

  bool get requiresCleanup => action != ClipboardCleanupAction.none;

  Map<String, Object> toJson() => {'action': action.name, 'reason': reason};
}

/// Non-throwing result for an unsupported clipboard format.
///
/// [supported] describes the requested format. When it is false,
/// [fallbackKind] names the safest readable representation from the available
/// formats, or is null when the clipboard must be rejected.
final class ClipboardDegradation {
  const ClipboardDegradation({
    required this.requestedKind,
    required this.supported,
    required this.code,
    required this.message,
    this.fallbackKind,
  });

  final ClipboardPayloadKind? requestedKind;
  final bool supported;
  final String code;
  final String message;
  final ClipboardPayloadKind? fallbackKind;

  bool get degradedToFallback => !supported && fallbackKind != null;
  bool get rejected => !supported && fallbackKind == null;

  Map<String, Object?> toJson() => {
    'requestedKind': requestedKind?.name,
    'supported': supported,
    'code': code,
    'message': message,
    if (fallbackKind != null) 'fallbackKind': fallbackKind!.name,
  };
}

/// Stateless clipboard MIME classification, support, authorization, cleanup
/// and degradation contract.
final class ClipboardMimeContract {
  const ClipboardMimeContract();

  /// Kinds whose reads require visible user authorization.
  static const Set<ClipboardPayloadKind> authorizationRequiredKinds = {
    ClipboardPayloadKind.image,
    ClipboardPayloadKind.file,
  };

  /// Audited clipboard support per platform.
  ///
  /// Text uses Flutter's `Clipboard` API on every target. HTML and URI
  /// read/write capability comes from the bundled `super_clipboard` package on
  /// the five native hosts. Image read/write uses `super_clipboard`, with the
  /// native `app.clipboard` channel supplementing image reads on iOS and image
  /// reads, image writes and file reads on desktop. File references are
  /// read-only through the desktop `app.clipboard` channel (`getClipboardFiles`
  /// on macOS/Windows/Linux); Android and iOS have no file channel and web is
  /// not a Kelivo host target.
  static const Map<
    ToolPlatform,
    Map<ClipboardPayloadKind, ClipboardFormatSupport>
  >
  platformSupport = {
    ToolPlatform.android: {
      ClipboardPayloadKind.text: ClipboardFormatSupport.readWrite,
      ClipboardPayloadKind.html: ClipboardFormatSupport.readWrite,
      ClipboardPayloadKind.uri: ClipboardFormatSupport.readWrite,
      ClipboardPayloadKind.image: ClipboardFormatSupport.readWrite,
      ClipboardPayloadKind.file: ClipboardFormatSupport.none,
    },
    ToolPlatform.ios: {
      ClipboardPayloadKind.text: ClipboardFormatSupport.readWrite,
      ClipboardPayloadKind.html: ClipboardFormatSupport.readWrite,
      ClipboardPayloadKind.uri: ClipboardFormatSupport.readWrite,
      ClipboardPayloadKind.image: ClipboardFormatSupport.readWrite,
      ClipboardPayloadKind.file: ClipboardFormatSupport.none,
    },
    ToolPlatform.macos: {
      ClipboardPayloadKind.text: ClipboardFormatSupport.readWrite,
      ClipboardPayloadKind.html: ClipboardFormatSupport.readWrite,
      ClipboardPayloadKind.uri: ClipboardFormatSupport.readWrite,
      ClipboardPayloadKind.image: ClipboardFormatSupport.readWrite,
      ClipboardPayloadKind.file: ClipboardFormatSupport.readOnly,
    },
    ToolPlatform.windows: {
      ClipboardPayloadKind.text: ClipboardFormatSupport.readWrite,
      ClipboardPayloadKind.html: ClipboardFormatSupport.readWrite,
      ClipboardPayloadKind.uri: ClipboardFormatSupport.readWrite,
      ClipboardPayloadKind.image: ClipboardFormatSupport.readWrite,
      ClipboardPayloadKind.file: ClipboardFormatSupport.readOnly,
    },
    ToolPlatform.linux: {
      ClipboardPayloadKind.text: ClipboardFormatSupport.readWrite,
      ClipboardPayloadKind.html: ClipboardFormatSupport.readWrite,
      ClipboardPayloadKind.uri: ClipboardFormatSupport.readWrite,
      ClipboardPayloadKind.image: ClipboardFormatSupport.readWrite,
      ClipboardPayloadKind.file: ClipboardFormatSupport.readOnly,
    },
    ToolPlatform.web: {
      ClipboardPayloadKind.text: ClipboardFormatSupport.readWrite,
      ClipboardPayloadKind.html: ClipboardFormatSupport.none,
      ClipboardPayloadKind.uri: ClipboardFormatSupport.none,
      ClipboardPayloadKind.image: ClipboardFormatSupport.none,
      ClipboardPayloadKind.file: ClipboardFormatSupport.none,
    },
  };

  static const Set<String> _fileMimeTypes = {
    'application/x-moz-file',
    'application/x-kelivo-file',
  };

  static const List<ClipboardPayloadKind> _fallbackOrder = [
    ClipboardPayloadKind.text,
    ClipboardPayloadKind.html,
    ClipboardPayloadKind.uri,
    ClipboardPayloadKind.image,
    ClipboardPayloadKind.file,
  ];

  static final RegExp _privateKey = RegExp(
    r'-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----',
    caseSensitive: false,
  );
  static final RegExp _privateKeyBlock = RegExp(
    r'-----BEGIN ([A-Z0-9 ]*?)PRIVATE KEY-----'
    r'(?:[\s\S]*?-----END \1PRIVATE KEY-----|[\s\S]*$)',
    caseSensitive: false,
  );
  static final RegExp _credentialAssignment = RegExp(
    r'\b((?:password|passwd|pwd|secret|api[_-]?key|access[_-]?token|refresh[_-]?token|auth[_-]?token|token)\s*[:=]\s*)\S+',
    caseSensitive: false,
  );
  static final RegExp _authorizationScheme = RegExp(
    r'\b(?:bearer|basic)\s+[A-Za-z0-9._~+/=-]{8,}',
    caseSensitive: false,
  );
  static final RegExp _knownKeyPrefix = RegExp(
    r'\b(?:sk-ant-|sk-|AIza|xai-|gsk_|hf_|AKIA|ghp_|gho_|ghs_|ghu_|github_pat_)[A-Za-z0-9_-]{8,}',
  );
  static final RegExp _jwt = RegExp(
    r'\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}',
  );
  static final RegExp _urlCredentials = RegExp(
    r'[a-z][a-z0-9+.-]*://[^/\s:@]+:[^/\s@]+@',
    caseSensitive: false,
  );

  ClipboardFormatSupport supportFor(
    ToolPlatform platform,
    ClipboardPayloadKind kind,
  ) => platformSupport[platform]?[kind] ?? ClipboardFormatSupport.none;

  /// Classifies one clipboard MIME type, ignoring parameters such as charset.
  ///
  /// For URI-list formats, pass the first URI as [uri] so `file://` references
  /// classify as [ClipboardPayloadKind.file]. Unknown formats return null.
  ClipboardPayloadKind? classifyMime(String mimeType, {String? uri}) {
    final normalized = mimeType.split(';').first.trim().toLowerCase();
    if (normalized.isEmpty) {
      return uri == null ? null : classifyUri(uri);
    }
    if (normalized == 'text/html' || normalized == 'application/xhtml+xml') {
      return ClipboardPayloadKind.html;
    }
    if (normalized == 'text/uri-list' || normalized == 'text/x-moz-url') {
      if (uri != null) {
        return classifyUri(uri) ?? ClipboardPayloadKind.uri;
      }
      return ClipboardPayloadKind.uri;
    }
    if (normalized.startsWith('image/')) return ClipboardPayloadKind.image;
    if (_fileMimeTypes.contains(normalized)) return ClipboardPayloadKind.file;
    if (normalized == 'text/plain' || normalized.startsWith('text/')) {
      return ClipboardPayloadKind.text;
    }
    return null;
  }

  /// Classifies a single URI as a file reference or a generic URI.
  ClipboardPayloadKind? classifyUri(String uri) {
    final value = uri.trim();
    if (value.isEmpty) return null;
    final parsed = Uri.tryParse(value);
    if (parsed == null || !parsed.hasScheme) return null;
    if (parsed.scheme.toLowerCase() == 'file') return ClipboardPayloadKind.file;
    return ClipboardPayloadKind.uri;
  }

  /// Classifies a clipboard's offered formats in order without duplicates.
  List<ClipboardPayloadKind> classifyMimeTypes(Iterable<String> mimeTypes) {
    final kinds = <ClipboardPayloadKind>{};
    for (final mimeType in mimeTypes) {
      final kind = classifyMime(mimeType);
      if (kind != null) kinds.add(kind);
    }
    return List.unmodifiable(kinds);
  }

  bool requiresReadAuthorization(ClipboardPayloadKind kind) =>
      authorizationRequiredKinds.contains(kind);

  /// Checks platform readability before authorization so unsupported hosts
  /// fail closed even when the caller claims authorization.
  ClipboardReadDecision evaluateRead({
    required ToolPlatform platform,
    required ClipboardPayloadKind kind,
    bool authorized = false,
  }) {
    if (!supportFor(platform, kind).canRead) {
      return ClipboardReadDecision(
        kind: kind,
        admission: ClipboardReadAdmission.unsupported,
        reason: 'unsupported_platform',
      );
    }
    if (requiresReadAuthorization(kind) && !authorized) {
      return ClipboardReadDecision(
        kind: kind,
        admission: ClipboardReadAdmission.authorizationRequired,
        reason: 'authorization_required',
      );
    }
    return ClipboardReadDecision(
      kind: kind,
      admission: ClipboardReadAdmission.allowed,
      reason: 'allowed',
    );
  }

  /// Detects common credential shapes in clipboard text, HTML or URI content.
  bool containsSensitiveContent(String content) {
    if (content.isEmpty) return false;
    return _privateKey.hasMatch(content) ||
        _credentialAssignment.hasMatch(content) ||
        _authorizationScheme.hasMatch(content) ||
        _knownKeyPrefix.hasMatch(content) ||
        _jwt.hasMatch(content) ||
        _urlCredentials.hasMatch(content);
  }

  /// Fixed placeholder replacing every detected sensitive span.
  static const String redactionPlaceholder = '[redacted]';

  /// Replaces every detected sensitive span in [content] with
  /// [redactionPlaceholder] while preserving surrounding text.
  ///
  /// Credential assignments keep the key name and separator visible
  /// (`password=[redacted]`). A private key block is replaced in full, from
  /// its `BEGIN` header through the matching `END` line (inclusive). An
  /// unterminated block is redacted through the end of the content.
  String redactSensitiveContent(String content) {
    if (content.isEmpty) return content;
    var redacted = content.replaceAll(_privateKeyBlock, redactionPlaceholder);
    redacted = redacted.replaceAllMapped(
      _credentialAssignment,
      (match) => '${match.group(1)}$redactionPlaceholder',
    );
    redacted = redacted.replaceAll(_authorizationScheme, redactionPlaceholder);
    redacted = redacted.replaceAll(_knownKeyPrefix, redactionPlaceholder);
    redacted = redacted.replaceAll(_jwt, redactionPlaceholder);
    redacted = redacted.replaceAll(_urlCredentials, redactionPlaceholder);
    return redacted;
  }

  /// Decides which cleanup must happen before content reaches the model.
  ///
  /// Binary image/file payloads are treated as sensitive and any temporary
  /// copies must be discarded. Text-like payloads with detected credentials
  /// must be redacted; ordinary content needs no cleanup.
  ClipboardCleanupDecision cleanupDecision({
    required ClipboardPayloadKind kind,
    String? content,
  }) {
    if (kind == ClipboardPayloadKind.image ||
        kind == ClipboardPayloadKind.file) {
      return const ClipboardCleanupDecision(
        ClipboardCleanupAction.discardTemporaryArtifacts,
        'sensitive_binary_payload',
      );
    }
    if (content != null && containsSensitiveContent(content)) {
      return const ClipboardCleanupDecision(
        ClipboardCleanupAction.redactSensitiveText,
        'sensitive_text_detected',
      );
    }
    return ClipboardCleanupDecision.keep;
  }

  /// Resolves an unsupported format to a safe readable fallback when available.
  ClipboardDegradation degradeUnsupportedFormat({
    required ToolPlatform platform,
    required String format,
    Iterable<String> availableFormats = const [],
  }) {
    final requestedKind = classifyMime(format);
    if (requestedKind != null && supportFor(platform, requestedKind).canRead) {
      return ClipboardDegradation(
        requestedKind: requestedKind,
        supported: true,
        code: 'supported',
        message: 'Clipboard format is supported on ${platform.name}.',
      );
    }

    final availableKinds = classifyMimeTypes(availableFormats).toSet();
    ClipboardPayloadKind? fallback;
    for (final kind in _fallbackOrder) {
      if (availableKinds.contains(kind) && supportFor(platform, kind).canRead) {
        fallback = kind;
        break;
      }
    }
    final label = format.trim().isEmpty ? 'unknown' : format.trim();
    return ClipboardDegradation(
      requestedKind: requestedKind,
      supported: false,
      code: 'unsupported_format',
      message: fallback == null
          ? 'Clipboard format $label is unsupported on ${platform.name}.'
          : 'Clipboard format $label is unsupported on ${platform.name}; '
                'degrade to ${fallback.name}.',
      fallbackKind: fallback,
    );
  }
}
