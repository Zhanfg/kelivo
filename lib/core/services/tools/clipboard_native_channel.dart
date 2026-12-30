import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'clipboard_mime_contract.dart';
import 'tool_capability_contract.dart';

/// Typed wrapper over the Android `app.clipboard_mime` method channel.
///
/// Native methods only return clipboard metadata, a URI string or HTML text;
/// they never return binary payloads. All failures cross this boundary as
/// typed results instead of exceptions.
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

  /// Image reads are not implemented in this delivery; admission only.
  ClipboardReadDecision imageReadAdmission() => _contract.evaluateRead(
    platform: _platform,
    kind: ClipboardPayloadKind.image,
  );

  /// File reads are not implemented in this delivery; admission only.
  ClipboardReadDecision fileReadAdmission() => _contract.evaluateRead(
    platform: _platform,
    kind: ClipboardPayloadKind.file,
  );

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
