import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

typedef _CoreVersionNative = Pointer<Utf8> Function();
typedef _CoreVersionDart = Pointer<Utf8> Function();

typedef _LastErrorNative = Pointer<Utf8> Function();
typedef _LastErrorDart = Pointer<Utf8> Function();

typedef _InitNative = Int32 Function(
  Pointer<Utf8> configDir,
  Pointer<Utf8> dataDir,
  Pointer<Utf8> cacheDir,
  Pointer<Utf8> downloadsDir,
  Int32 apiId,
  Pointer<Utf8> apiHash,
);
typedef _InitDart = int Function(
  Pointer<Utf8> configDir,
  Pointer<Utf8> dataDir,
  Pointer<Utf8> cacheDir,
  Pointer<Utf8> downloadsDir,
  int apiId,
  Pointer<Utf8> apiHash,
);

typedef _SendCommandNative = Int32 Function(Pointer<Utf8> cmdJson);
typedef _SendCommandDart = int Function(Pointer<Utf8> cmdJson);

typedef _WaitEventNative = Pointer<Utf8> Function();
typedef _WaitEventDart = Pointer<Utf8> Function();

typedef _ShutdownNative = Int32 Function();
typedef _ShutdownDart = int Function();

typedef _FreeStringNative = Void Function(Pointer<Utf8> ptr);
typedef _FreeStringDart = void Function(Pointer<Utf8> ptr);

DynamicLibrary _openNativeLibrary() {
  if (Platform.isAndroid || Platform.isLinux) {
    return DynamicLibrary.open('libtelefast_mobile_ffi.so');
  }
  if (Platform.isIOS || Platform.isMacOS) {
    return DynamicLibrary.process();
  }
  if (Platform.isWindows) {
    return DynamicLibrary.open('telefast_mobile_ffi.dll');
  }
  throw UnsupportedError('Unsupported platform for TeleFast FFI');
}

/// Dedicated background isolate loop that blocks on Rust's `telefast_wait_event()`.
/// Consumes 0% CPU while idle and forwards JSON events instantly over [SendPort].
void _eventPumpIsolate(SendPort mainPort) {
  final lib = _openNativeLibrary();
  final waitEvent = lib.lookupFunction<_WaitEventNative, _WaitEventDart>(
    'telefast_wait_event',
  );
  final freeString = lib.lookupFunction<_FreeStringNative, _FreeStringDart>(
    'telefast_free_string',
  );

  while (true) {
    final ptr = waitEvent();
    if (ptr == nullptr) {
      break;
    }
    try {
      final jsonStr = ptr.toDartString();
      mainPort.send(jsonStr);
    } finally {
      freeString(ptr);
    }
  }
  mainPort.send(null);
}

/// Low-level stateless FFI wrapper over `crates/telefast-mobile-ffi`.
class TeleFastFfiService {
  DynamicLibrary? _lib;
  _CoreVersionDart? _coreVersion;
  _LastErrorDart? _lastError;
  _InitDart? _init;
  _SendCommandDart? _sendCommand;
  _ShutdownDart? _shutdown;
  _FreeStringDart? _freeString;

  Isolate? _pumpIsolate;
  ReceivePort? _receivePort;
  final StreamController<Map<String, dynamic>> _eventsController =
      StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get events => _eventsController.stream;

  void _ensureLoaded() {
    if (_lib != null) return;
    final lib = _openNativeLibrary();
    _lib = lib;
    _coreVersion = lib.lookupFunction<_CoreVersionNative, _CoreVersionDart>(
      'telefast_core_version',
    );
    _lastError = lib.lookupFunction<_LastErrorNative, _LastErrorDart>(
      'telefast_last_error',
    );
    _init = lib.lookupFunction<_InitNative, _InitDart>('telefast_init');
    _sendCommand = lib.lookupFunction<_SendCommandNative, _SendCommandDart>(
      'telefast_send_command',
    );
    _shutdown = lib.lookupFunction<_ShutdownNative, _ShutdownDart>(
      'telefast_shutdown',
    );
    _freeString = lib.lookupFunction<_FreeStringNative, _FreeStringDart>(
      'telefast_free_string',
    );
  }

  String coreVersion() {
    _ensureLoaded();
    final ptr = _coreVersion!();
    if (ptr == nullptr) return 'unknown';
    return ptr.toDartString();
  }

  String? _readLastError() {
    final ptr = _lastError!();
    if (ptr == nullptr) return null;
    try {
      return ptr.toDartString();
    } finally {
      _freeString!(ptr);
    }
  }

  Future<void> initialize({
    required String configDir,
    required String dataDir,
    required String cacheDir,
    required String downloadsDir,
    int apiId = 0,
    String apiHash = '',
  }) async {
    _ensureLoaded();

    final cfgPtr = configDir.toNativeUtf8();
    final dataPtr = dataDir.toNativeUtf8();
    final cachePtr = cacheDir.toNativeUtf8();
    final dlPtr = downloadsDir.toNativeUtf8();
    final hashPtr = apiHash.toNativeUtf8();

    try {
      final rc = _init!(cfgPtr, dataPtr, cachePtr, dlPtr, apiId, hashPtr);
      if (rc != 0) {
        final err = _readLastError() ?? 'Unknown Rust init error ($rc)';
        throw StateError('Failed to initialize TeleFast Rust core: $err');
      }
    } finally {
      calloc.free(cfgPtr);
      calloc.free(dataPtr);
      calloc.free(cachePtr);
      calloc.free(dlPtr);
      calloc.free(hashPtr);
    }

    await _startEventPump();
  }

  Future<void> _startEventPump() async {
    _pumpIsolate?.kill(priority: Isolate.immediate);
    _receivePort?.close();

    final port = ReceivePort();
    _receivePort = port;
    port.listen((dynamic raw) {
      if (raw is String) {
        try {
          final decoded = jsonDecode(raw);
          if (decoded is Map<String, dynamic>) {
            _eventsController.add(decoded);
          }
        } catch (_) {
          // Ignore malformed event payloads safely.
        }
      }
    });

    _pumpIsolate = await Isolate.spawn<SendPort>(
      _eventPumpIsolate,
      port.sendPort,
      debugName: 'telefast-rust-event-pump',
    );
  }

  void sendCommand(String type, [Map<String, dynamic>? data]) {
    _ensureLoaded();
    final payload = data == null ? {'type': type} : {'type': type, 'data': data};
    final encoded = jsonEncode(payload);
    final ptr = encoded.toNativeUtf8();
    try {
      final rc = _sendCommand!(ptr);
      if (rc != 0) {
        final err = _readLastError() ?? 'Unknown Rust command error ($rc)';
        throw StateError('Command $type failed: $err');
      }
    } finally {
      calloc.free(ptr);
    }
  }

  Future<void> dispose() async {
    if (_shutdown != null) {
      _shutdown!();
    }
    _pumpIsolate?.kill(priority: Isolate.immediate);
    _pumpIsolate = null;
    _receivePort?.close();
    _receivePort = null;
    await _eventsController.close();
  }
}
