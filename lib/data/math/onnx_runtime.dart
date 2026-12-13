import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// A minimal binding to ONNX Runtime's C API, with just what
/// on-device math recognition needs.
///
/// On Android the library comes from Microsoft's onnxruntime-android
/// package (see android/app/build.gradle.kts). Other platforms don't
/// ship it, so [OnnxRuntime.open] fails there unless a path is given.
///
/// Calls are synchronous: use this from a background isolate.
final class OnnxRuntime {
  new _(this._api);

  /// Oldest C API version with everything used here (ONNX Runtime 1.17).
  static const apiVersion = 17;

  /// Loads the library from [path], or from the platform's default name.
  ///
  /// Throws [OnnxRuntimeException] if it can't be loaded.
  factory open([String? path]) {
    final DynamicLibrary library;
    try {
      library = DynamicLibrary.open(path ?? defaultLibraryName);
    } on ArgumentError catch (e) {
      throw OnnxRuntimeException('Could not load ONNX Runtime: ${e.message}');
    }
    final getApiBase = library
        .lookupFunction<
          Pointer<_OrtApiBase> Function(),
          Pointer<_OrtApiBase> Function()
        >('OrtGetApiBase');
    final getApi = getApiBase().ref.getApi
        .asFunction<Pointer<Pointer<Void>> Function(int)>();
    final api = getApi(apiVersion);
    if (api == nullptr) {
      throw const OnnxRuntimeException('ONNX Runtime is too old');
    }
    return OnnxRuntime._(api);
  }

  static String get defaultLibraryName {
    if (Platform.isWindows) return 'onnxruntime.dll';
    if (Platform.isMacOS || Platform.isIOS) return 'libonnxruntime.dylib';
    return 'libonnxruntime.so';
  }

  /// Whether the library can be loaded on this device.
  static bool isAvailable([String? path]) {
    try {
      OnnxRuntime.open(path);
      return true;
    } on OnnxRuntimeException {
      return false;
    }
  }

  final Pointer<Pointer<Void>> _api;

  // Positions of functions in OrtApi (onnxruntime_c_api.h). OrtApi only
  // ever grows, so these never change.
  late final _getErrorMessage = _at<_ErrorMessageC>(2)
      .asFunction<_ErrorMessage>();
  late final _createEnv = _at<_CreateEnvC>(3).asFunction<_CreateEnv>();
  late final _disableTelemetryEvents = _at<_EnvC>(6).asFunction<_Env>();
  late final _createSession = _at<_CreateSessionC>(7)
      .asFunction<_CreateSession>();
  late final _run = _at<_RunC>(9).asFunction<_Run>();
  late final _createSessionOptions = _at<_OutC>(10).asFunction<_Out>();
  late final _setIntraOpNumThreads = _at<_SetIntC>(24).asFunction<_SetInt>();
  late final _createTensorWithData = _at<_CreateTensorC>(49)
      .asFunction<_CreateTensor>();
  late final _getTensorMutableData = _at<_GetOutC>(51).asFunction<_GetOut>();
  late final _getDimensionsCount = _at<_GetSizeC>(61).asFunction<_GetSize>();
  late final _getDimensions = _at<_GetDimensionsC>(62)
      .asFunction<_GetDimensions>();
  late final _getTensorTypeAndShape = _at<_GetOutC>(65).asFunction<_GetOut>();
  late final _createCpuMemoryInfo = _at<_CreateMemoryInfoC>(69)
      .asFunction<_CreateMemoryInfo>();
  late final _releaseEnv = _at<_ReleaseC>(92).asFunction<_Release>();
  late final _releaseStatus = _at<_ReleaseC>(93).asFunction<_Release>();
  late final _releaseMemoryInfo = _at<_ReleaseC>(94).asFunction<_Release>();
  late final _releaseSession = _at<_ReleaseC>(95).asFunction<_Release>();
  late final _releaseValue = _at<_ReleaseC>(96).asFunction<_Release>();
  late final _releaseTensorTypeAndShapeInfo = _at<_ReleaseC>(99)
      .asFunction<_Release>();
  late final _releaseSessionOptions = _at<_ReleaseC>(100)
      .asFunction<_Release>();

  Pointer<NativeFunction<T>> _at<T extends Function>(int index) =>
      _api[index].cast<NativeFunction<T>>();

  /// Throws if [status] is an error, and releases it.
  void _check(Pointer<Void> status) {
    if (status == nullptr) return;
    final message = _getErrorMessage(status).toDartString();
    _releaseStatus(status);
    throw OnnxRuntimeException(message);
  }

  Pointer<Void>? _envHandle;
  Pointer<Void> get _env => _envHandle ??= using<Pointer<Void>>((arena) {
    final out = arena<Pointer<Void>>();
    _check(
      _createEnv(_warningLevel, 'saber'.toNativeUtf8(allocator: arena), out),
    );
    // ONNX Runtime can report usage to Microsoft on some platforms.
    _check(_disableTelemetryEvents(out.value));
    return out.value;
  });

  Pointer<Void>? _cpuMemoryHandle;
  Pointer<Void> get _cpuMemory =>
      _cpuMemoryHandle ??= using<Pointer<Void>>((arena) {
        final out = arena<Pointer<Void>>();
        _check(_createCpuMemoryInfo(_arenaAllocator, _defaultMemType, out));
        return out.value;
      });

  /// Loads the model at [path].
  OrtSession openSession(String path, {int threads = 0}) => using((arena) {
    final options = arena<Pointer<Void>>();
    _check(_createSessionOptions(options));
    try {
      if (threads > 0) _check(_setIntraOpNumThreads(options.value, threads));
      final Pointer<Void> nativePath = Platform.isWindows
          ? path.toNativeUtf16(allocator: arena).cast()
          : path.toNativeUtf8(allocator: arena).cast();
      final session = arena<Pointer<Void>>();
      _check(_createSession(_env, nativePath, options.value, session));
      return OrtSession._(this, session.value);
    } finally {
      _releaseSessionOptions(options.value);
    }
  });

  OrtValue float32Tensor(Float32List data, List<int> shape) => _tensor(
    data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    shape,
    _float,
  );

  OrtValue int64Tensor(Int64List data, List<int> shape) => _tensor(
    data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    shape,
    _int64,
  );

  OrtValue boolTensor(List<bool> data, List<int> shape) => _tensor(
    Uint8List.fromList([
      for (final b in data)
        if (b) 1 else 0,
    ]),
    shape,
    _bool,
  );

  /// Copies [bytes] into native memory owned by the returned value.
  OrtValue _tensor(Uint8List bytes, List<int> shape, int type) {
    // ONNX Runtime wants a valid pointer even for an empty tensor.
    final data = malloc<Uint8>(bytes.isEmpty ? 1 : bytes.length);
    data.asTypedList(bytes.length).setAll(0, bytes);
    try {
      return using((arena) {
        final nativeShape = arena<Int64>(shape.isEmpty ? 1 : shape.length);
        for (var i = 0; i < shape.length; i++) {
          nativeShape[i] = shape[i];
        }
        final out = arena<Pointer<Void>>();
        _check(
          _createTensorWithData(
            _cpuMemory,
            data.cast(),
            bytes.length,
            nativeShape,
            shape.length,
            type,
            out,
          ),
        );
        return OrtValue._(this, out.value, data);
      });
    } catch (_) {
      malloc.free(data);
      rethrow;
    }
  }

  /// Releases the environment. Sessions must be closed first.
  void close() {
    if (_cpuMemoryHandle case final memory?) _releaseMemoryInfo(memory);
    if (_envHandle case final env?) _releaseEnv(env);
    _cpuMemoryHandle = _envHandle = null;
  }

  static const _warningLevel = 2; // ORT_LOGGING_LEVEL_WARNING
  static const _arenaAllocator = 1; // OrtArenaAllocator
  static const _defaultMemType = 0; // OrtMemTypeDefault
  static const _float = 1; // ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT
  static const _int64 = 7; // ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64
  static const _bool = 9; // ONNX_TENSOR_ELEMENT_DATA_TYPE_BOOL
}

/// A loaded model.
final class OrtSession {
  new _(this._runtime, this._handle);

  final OnnxRuntime _runtime;
  Pointer<Void> _handle;

  /// Native copies of input and output names, kept for the session's life.
  final _names = <String, Pointer<Utf8>>{};

  Pointer<Utf8> _name(String name) =>
      _names.putIfAbsent(name, () => name.toNativeUtf8());

  /// Runs the model. The caller owns the returned values.
  List<OrtValue> run(Map<String, OrtValue> inputs, List<String> outputNames) {
    if (_handle == nullptr) throw StateError('Session is closed');
    return using((arena) {
      final inputNames = arena<Pointer<Utf8>>(inputs.length);
      final inputValues = arena<Pointer<Void>>(inputs.length);
      var i = 0;
      for (final MapEntry(:key, :value) in inputs.entries) {
        inputNames[i] = _name(key);
        inputValues[i] = value._handle;
        i++;
      }
      final nativeOutputNames = arena<Pointer<Utf8>>(outputNames.length);
      final outputs = arena<Pointer<Void>>(outputNames.length);
      for (var j = 0; j < outputNames.length; j++) {
        nativeOutputNames[j] = _name(outputNames[j]);
        outputs[j] = nullptr;
      }
      _runtime._check(
        _runtime._run(
          _handle,
          nullptr,
          inputNames,
          inputValues,
          inputs.length,
          nativeOutputNames,
          outputNames.length,
          outputs,
        ),
      );
      return [
        for (var j = 0; j < outputNames.length; j++)
          OrtValue._(_runtime, outputs[j], null),
      ];
    });
  }

  void close() {
    if (_handle == nullptr) return;
    _runtime._releaseSession(_handle);
    _handle = nullptr;
    _names.values.forEach(malloc.free);
    _names.clear();
  }
}

/// A tensor, in native memory until [release]d.
final class OrtValue {
  new _(this._runtime, this._handle, this._data);

  final OnnxRuntime _runtime;
  Pointer<Void> _handle;

  /// Memory we allocated for the tensor's data, or null if ONNX Runtime
  /// owns it (outputs).
  final Pointer<Uint8>? _data;

  List<int> get shape => using((arena) {
    final info = arena<Pointer<Void>>();
    _runtime._check(_runtime._getTensorTypeAndShape(_handle, info));
    try {
      final count = arena<Size>();
      _runtime._check(_runtime._getDimensionsCount(info.value, count));
      final dims = arena<Int64>(count.value == 0 ? 1 : count.value);
      _runtime._check(_runtime._getDimensions(info.value, dims, count.value));
      return [for (var i = 0; i < count.value; i++) dims[i]];
    } finally {
      _runtime._releaseTensorTypeAndShapeInfo(info.value);
    }
  });

  /// A copy of a float tensor's data.
  Float32List toFloat32List() => using((arena) {
    final length = shape.fold(1, (a, b) => a * b);
    final data = arena<Pointer<Void>>();
    _runtime._check(_runtime._getTensorMutableData(_handle, data));
    return Float32List.fromList(data.value.cast<Float>().asTypedList(length));
  });

  void release() {
    if (_handle == nullptr) return;
    _runtime._releaseValue(_handle);
    _handle = nullptr;
    if (_data != null) malloc.free(_data);
  }
}

final class _OrtApiBase extends Struct {
  external Pointer<NativeFunction<Pointer<Pointer<Void>> Function(Uint32)>>
  getApi;
  external Pointer<NativeFunction<Pointer<Utf8> Function()>> getVersionString;
}

class OnnxRuntimeException implements Exception {
  const new(this.message);

  final String message;

  @override
  String toString() => 'OnnxRuntimeException: $message';
}

// OrtApi signatures. Every function returns an OrtStatus*, null on success.
typedef _Status = Pointer<Void>;
typedef _ErrorMessageC = Pointer<Utf8> Function(_Status);
typedef _ErrorMessage = Pointer<Utf8> Function(_Status);
typedef _CreateEnvC = _Status Function(
  Int32,
  Pointer<Utf8>,
  Pointer<Pointer<Void>>,
);
typedef _CreateEnv = _Status Function(
  int,
  Pointer<Utf8>,
  Pointer<Pointer<Void>>,
);
typedef _CreateSessionC = _Status Function(
  Pointer<Void>,
  Pointer<Void>,
  Pointer<Void>,
  Pointer<Pointer<Void>>,
);
typedef _CreateSession = _Status Function(
  Pointer<Void>,
  Pointer<Void>,
  Pointer<Void>,
  Pointer<Pointer<Void>>,
);
typedef _RunC = _Status Function(
  Pointer<Void>,
  Pointer<Void>,
  Pointer<Pointer<Utf8>>,
  Pointer<Pointer<Void>>,
  Size,
  Pointer<Pointer<Utf8>>,
  Size,
  Pointer<Pointer<Void>>,
);
typedef _Run = _Status Function(
  Pointer<Void>,
  Pointer<Void>,
  Pointer<Pointer<Utf8>>,
  Pointer<Pointer<Void>>,
  int,
  Pointer<Pointer<Utf8>>,
  int,
  Pointer<Pointer<Void>>,
);
typedef _EnvC = _Status Function(Pointer<Void>);
typedef _Env = _Status Function(Pointer<Void>);
typedef _OutC = _Status Function(Pointer<Pointer<Void>>);
typedef _Out = _Status Function(Pointer<Pointer<Void>>);
typedef _SetIntC = _Status Function(Pointer<Void>, Int32);
typedef _SetInt = _Status Function(Pointer<Void>, int);
typedef _CreateTensorC = _Status Function(
  Pointer<Void>,
  Pointer<Void>,
  Size,
  Pointer<Int64>,
  Size,
  Int32,
  Pointer<Pointer<Void>>,
);
typedef _CreateTensor = _Status Function(
  Pointer<Void>,
  Pointer<Void>,
  int,
  Pointer<Int64>,
  int,
  int,
  Pointer<Pointer<Void>>,
);
typedef _GetOutC = _Status Function(Pointer<Void>, Pointer<Pointer<Void>>);
typedef _GetOut = _Status Function(Pointer<Void>, Pointer<Pointer<Void>>);
typedef _GetSizeC = _Status Function(Pointer<Void>, Pointer<Size>);
typedef _GetSize = _Status Function(Pointer<Void>, Pointer<Size>);
typedef _GetDimensionsC = _Status Function(Pointer<Void>, Pointer<Int64>, Size);
typedef _GetDimensions = _Status Function(Pointer<Void>, Pointer<Int64>, int);
typedef _CreateMemoryInfoC = _Status Function(
  Int32,
  Int32,
  Pointer<Pointer<Void>>,
);
typedef _CreateMemoryInfo = _Status Function(int, int, Pointer<Pointer<Void>>);
typedef _ReleaseC = Void Function(Pointer<Void>);
typedef _Release = void Function(Pointer<Void>);
