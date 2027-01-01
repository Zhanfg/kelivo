import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'clipboard_mime_contract.dart';
import 'tool_capability_contract.dart';

/// Typed wrapper over the Android `app.clipboard_mime` method channel.
///
/// Native methods return clipboard metadata, a URI string, HTML text, or
/// bounded image/file content bytes up to [maxContentBytes]; they never return
/// the clipboard URI. All failures cross this boundary as typed results
/// instead of exceptions.
final class ClipboardNativeChannel {
  ClipboardNativeChannel({
    MethodChannel? channel,
    ToolPlatform? platform,
    ClipboardMimeContract contract = const ClipboardMimeContract(),
  }) : _channel = channel ?? const MethodChannel(channelName),
       _platform = platform ?? _hostPlatform(),
       // ignore: prefer_initializing_formals
       _contract = contract;

  static const String channelName = 'app.clipboard_mime';

  /// Hard cap on clipboard content transferred to Dart, in raw bytes.
  static const int maxContentBytes = 4 * 1024 * 1024;

  final MethodChannel _channel;
  final ToolPlatform _platform;
  final ClipboardMimeContract _contract;

  /// Fetches the clipboard's offered MIME types and classifies them.
  ///
  /// The result never contains clipboard content.
  Future<ClipboardDescription> describe() async {
    try {
      final raw = await _channel.invokeMethod<Object?>('describe');
      final mimeTypes = <String>[];
      if (raw is Map) {
        final values = raw['mimeTypes'];
        if (values is List) {
          for (final value in values) {
            if (value is String) mimeTypes.add(value);
          }
        }
      }
      final types = List<String>.unmodifiable(mimeTypes);
      return ClipboardDescription(
        mimeTypes: types,
        kinds: _contract.classifyMimeTypes(types),
      );
    } on MissingPluginException {
      return ClipboardDescription(
        mimeTypes: const [],
        kinds: const [],
        degradation: _degradation(
          requestedKind: null,
          code: 'native_channel_unavailable',
          message:
              'Clipboard native channel is unavailable on ${_platform.name}.',
        ),
      );
    } on PlatformException catch (error) {
      return ClipboardDescription(
        mimeTypes: const [],
        kinds: const [],
        degradation: _degradation(
          requestedKind: null,
          code: 'native_channel_error',
          message:
              'Clipboard describe failed on ${_platform.name}: ${error.code}.',
        ),
      );
    }
  }

  /// Reads the first clipboard item URI as a string, or null when absent.
  Future<ClipboardReadResult> readUri({required bool authorized}) => _read(
    kind: ClipboardPayloadKind.uri,
    method: 'readUri',
    authorized: authorized,
  );

  /// Reads the first clipboard item HTML text, or null when absent.
  Future<ClipboardReadResult> readHtml({required bool authorized}) => _read(
    kind: ClipboardPayloadKind.html,
    method: 'readHtml',
    authorized: authorized,
  );

  /// Reads image metadata without content bytes or the clipboard URI.
  Future<ClipboardMetadataResult> readImageMetadata({
    required bool authorized,
  }) => _readMetadata(
    kind: ClipboardPayloadKind.image,
    method: 'readImageMeta',
    authorized: authorized,
  );

  /// Reads file metadata without content bytes or the clipboard URI.
  Future<ClipboardMetadataResult> readFileMetadata({
    required bool authorized,
  }) => _readMetadata(
    kind: ClipboardPayloadKind.file,
    method: 'readFileMeta',
    authorized: authorized,
  );

  /// Reads image metadata and content bytes up to [maxContentBytes].
  Future<ClipboardContentResult> readImageContent({required bool authorized}) =>
      _readContent(
        kind: ClipboardPayloadKind.image,
        method: 'readImageContent',
        authorized: authorized,
      );

  /// Reads file metadata and content bytes up to [maxContentBytes].
  Future<ClipboardContentResult> readFileContent({required bool authorized}) =>
      _readContent(
        kind: ClipboardPayloadKind.file,
        method: 'readFileContent',
        authorized: authorized,
      );

  /// Admission for image reads without invoking the native channel.
  ClipboardReadDecision imageReadAdmission() => _contract.evaluateRead(
    platform: _platform,
    kind: ClipboardPayloadKind.image,
  );

  /// Admission for file reads without invoking the native channel.
  ClipboardReadDecision fileReadAdmission() => _contract.evaluateRead(
    platform: _platform,
    kind: ClipboardPayloadKind.file,
  );

  static const Set<String> _metadataKeys = {
    'mimeType',
    'size',
    'displayName',
    'width',
    'height',
  };

  Map<String, Object?> _metadataFrom(Map<Object?, Object?> raw) {
    final metadata = <String, Object?>{};
    for (final entry in raw.entries) {
      final key = entry.key;
      if (key is String && _metadataKeys.contains(key)) {
        metadata[key] = entry.value;
      }
    }
    return Map<String, Object?>.unmodifiable(metadata);
  }

  Future<ClipboardMetadataResult> _readMetadata({
    required ClipboardPayloadKind kind,
    required String method,
    required bool authorized,
  }) async {
    final decision = _contract.evaluateRead(
      platform: _platform,
      kind: kind,
      authorized: authorized,
    );
    if (!decision.allowed) {
      return ClipboardMetadataResult(decision: decision);
    }
    try {
      final raw = await _channel.invokeMethod<Object?>(method);
      return ClipboardMetadataResult(
        decision: decision,
        metadata: raw is Map
            ? _metadataFrom(raw.cast<Object?, Object?>())
            : null,
      );
    } on MissingPluginException {
      return ClipboardMetadataResult(
        decision: decision,
        degradation: _degradation(
          requestedKind: kind,
          code: 'native_channel_unavailable',
          message:
              'Clipboard native channel is unavailable on ${_platform.name}.',
        ),
      );
    } on PlatformException catch (error) {
      return ClipboardMetadataResult(
        decision: decision,
        degradation: _degradation(
          requestedKind: kind,
          code: 'native_channel_error',
          message:
              'Clipboard ${kind.name} read failed on ${_platform.name}: '
              '${error.code}.',
        ),
      );
    }
  }

  Future<ClipboardContentResult> _readContent({
    required ClipboardPayloadKind kind,
    required String method,
    required bool authorized,
  }) async {
    final decision = _contract.evaluateRead(
      platform: _platform,
      kind: kind,
      authorized: authorized,
    );
    if (!decision.allowed) {
      return ClipboardContentResult(decision: decision);
    }
    try {
      final raw = await _channel.invokeMethod<Object?>(method);
      if (raw is! Map) {
        return ClipboardContentResult(decision: decision);
      }
      final fields = raw.cast<Object?, Object?>();
      final metadata = _metadataFrom(fields);
      final bytes = _bytesFrom(fields['bytes']);
      final tooLarge =
          fields['tooLarge'] == true ||
          (bytes != null && bytes.length > maxContentBytes);
      return ClipboardContentResult(
        decision: decision,
        metadata: metadata,
        bytes: tooLarge ? null : bytes,
        tooLarge: tooLarge,
      );
    } on MissingPluginException {
      return ClipboardContentResult(
        decision: decision,
        degradation: _degradation(
          requestedKind: kind,
          code: 'native_channel_unavailable',
          message:
              'Clipboard native channel is unavailable on ${_platform.name}.',
        ),
      );
    } on PlatformException catch (error) {
      return ClipboardContentResult(
        decision: decision,
        degradation: _degradation(
          requestedKind: kind,
          code: 'native_channel_error',
          message:
              'Clipboard ${kind.name} read failed on ${_platform.name}: '
              '${error.code}.',
        ),
      );
    }
  }

  Future<ClipboardReadResult> _read({
    required ClipboardPayloadKind kind,
    required String method,
    required bool authorized,
  }) async {
    final decision = _contract.evaluateRead(
      platform: _platform,
      kind: kind,
      authorized: authorized,
    );
    if (!decision.allowed) {
      return ClipboardReadResult(decision: decision);
    }
    try {
      final raw = await _channel.invokeMethod<Object?>(method);
      return ClipboardReadResult(
        decision: decision,
        value: raw is String ? raw : null,
      );
    } on MissingPluginException {
      return ClipboardReadResult(
        decision: decision,
        degradation: _degradation(
          requestedKind: kind,
          code: 'native_channel_unavailable',
          message:
              'Clipboard native channel is unavailable on ${_platform.name}.',
        ),
      );
    } on PlatformException catch (error) {
      return ClipboardReadResult(
        decision: decision,
        degradation: _degradation(
          requestedKind: kind,
          code: 'native_channel_error',
          message:
              'Clipboard ${kind.name} read failed on ${_platform.name}: '
              '${error.code}.',
        ),
      );
    }
  }

  ClipboardDegradation _degradation({
    required ClipboardPayloadKind? requestedKind,
    required String code,
    required String message,
  }) => ClipboardDegradation(
    requestedKind: requestedKind,
    supported: false,
    code: code,
    message: message,
  );
}

Uint8List? _bytesFrom(Object? raw) {
  if (raw is Uint8List) return raw;
  if (raw is List) {
    final bytes = Uint8List(raw.length);
    for (var i = 0; i < raw.length; i++) {
      final value = raw[i];
      if (value is! int || value < 0 || value > 255) return null;
      bytes[i] = value;
    }
    return bytes;
  }
  return null;
}

ToolPlatform _hostPlatform() {
  if (kIsWeb) return ToolPlatform.web;
  return switch (defaultTargetPlatform) {
    TargetPlatform.android => ToolPlatform.android,
    TargetPlatform.iOS => ToolPlatform.ios,
    TargetPlatform.macOS => ToolPlatform.macos,
    TargetPlatform.windows => ToolPlatform.windows,
    TargetPlatform.linux => ToolPlatform.linux,
    TargetPlatform.fuchsia => ToolPlatform.web,
  };
}

/// MIME metadata advertised by the clipboard, with no clipboard content.
final class ClipboardDescription {
  const ClipboardDescription({
    required this.mimeTypes,
    required this.kinds,
    this.degradation,
  });

  final List<String> mimeTypes;
  final List<ClipboardPayloadKind> kinds;
  final ClipboardDegradation? degradation;

  bool get available => degradation == null;

  Map<String, Object?> toJson() => {
    'mimeTypes': mimeTypes,
    'kinds': [for (final kind in kinds) kind.name],
    if (degradation != null) 'degradation': degradation!.toJson(),
  };
}

/// Non-throwing result for an image or file clipboard metadata read.
final class ClipboardMetadataResult {
  const ClipboardMetadataResult({
    required this.decision,
    this.metadata,
    this.degradation,
  });

  final ClipboardReadDecision decision;
  final Map<String, Object?>? metadata;
  final ClipboardDegradation? degradation;

  bool get allowed => decision.allowed;
  bool get hasMetadata => metadata != null;
  bool get degraded => degradation != null;
}

/// Non-throwing result for an image or file clipboard content read.
final class ClipboardContentResult {
  const ClipboardContentResult({
    required this.decision,
    this.metadata,
    this.bytes,
    this.tooLarge = false,
    this.degradation,
  });

  final ClipboardReadDecision decision;
  final Map<String, Object?>? metadata;
  final Uint8List? bytes;
  final bool tooLarge;
  final ClipboardDegradation? degradation;

  bool get allowed => decision.allowed;
  bool get hasMetadata => metadata != null;
  bool get hasBytes => bytes != null;
  bool get degraded => degradation != null;
}

/// Non-throwing result for an HTML or URI clipboard read.
final class ClipboardReadResult {
  const ClipboardReadResult({
    required this.decision,
    this.value,
    this.degradation,
  });

  final ClipboardReadDecision decision;
  final String? value;
  final ClipboardDegradation? degradation;

  bool get allowed => decision.allowed;
  bool get hasValue => value != null;
  bool get degraded => degradation != null;
}
