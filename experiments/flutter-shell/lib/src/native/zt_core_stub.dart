/// Web 端 [ZtCore] 占位实现：Web 没有原生动态库与 FFI，[maybe] 恒为 null，
/// 界面按「Rust 核未加载」降级（同 Windows 未带 `zt_core.dll` 的纯界面预览）。

const Map<String, dynamic> _unavailable = <String, dynamic>{
  'ok': false,
  'error': 'zt_core unavailable on web',
};

class ZtCore {
  static ZtCore? get maybe => null;

  int get abiVersion => 0;

  String get version => '';

  bool get supportsApiRequest => false;

  Map<String, dynamic> apiRequest(Map<String, dynamic> request) => const <String, dynamic>{
        'ok': false,
        'status': 0,
        'body': '',
        'cookie': null,
        'error': 'zt_core unavailable on web',
      };

  bool get supportsDb => false;

  Map<String, dynamic> dbOpen(String path) => _unavailable;

  Map<String, dynamic> dbClose() => _unavailable;

  Map<String, dynamic> dbPrefsGet(String key) => const <String, dynamic>{
        'ok': false,
        'value': null,
        'error': 'zt_core unavailable on web',
      };

  Map<String, dynamic> dbPrefsSet(String key, String value) => _unavailable;

  Map<String, dynamic> dbPrefsRemove(String key) => _unavailable;

  bool get supportsDbInvoke => false;

  Map<String, dynamic> dbInvoke(String method, {Map<String, dynamic>? args}) => const <String, dynamic>{
        'ok': false,
        'result': null,
        'error': 'zt_core unavailable on web',
      };

  bool get supportsWebdav => false;

  Map<String, dynamic> webdavListAudio(Map<String, dynamic> request) => const <String, dynamic>{
        'ok': false,
        'tracks': <Object?>[],
        'error': 'zt_core unavailable on web',
      };

  Map<String, dynamic> webdavCacheAudio(Map<String, dynamic> request) => const <String, dynamic>{
        'ok': false,
        'path': null,
        'mime': null,
        'cached': false,
        'size': 0,
        'error': 'zt_core unavailable on web',
      };

  bool get supportsMedia => false;

  bool get supportsSync => false;

  bool get supportsNagi => false;

  Map<String, dynamic> mediaMetadataUpdate(Map<String, dynamic> metadata) => _unavailable;

  Map<String, dynamic> mediaPlaybackUpdate(Map<String, dynamic> playback) => _unavailable;

  Map<String, dynamic> mediaSnapshot() => _unavailable;

  Map<String, dynamic> mediaReset() => _unavailable;

  Map<String, dynamic> pendingActionPush(Map<String, dynamic> request) => _unavailable;

  Map<String, dynamic> pendingActionPoll() => _unavailable;

  Map<String, dynamic> pendingActionClear() => _unavailable;

  bool nagiBridgeEnabled() => false;

  Map<String, dynamic> nagiBridgePublish(Map<String, dynamic> request) => _unavailable;

  Map<String, dynamic> nagiBridgePayload(Map<String, dynamic> request) => _unavailable;

  Map<String, dynamic> syncSetSession(Map<String, dynamic> session) => _unavailable;

  Map<String, dynamic> syncClearSession() => _unavailable;

  Map<String, dynamic> syncStatus(int userId) => const <String, dynamic>{
        'ok': false,
        'active': false,
        'pending': 0,
        'lastSyncAt': 0,
        'error': 'zt_core unavailable on web',
      };

  Map<String, dynamic> syncFlush(Map<String, dynamic> request) => _unavailable;

  Map<String, dynamic> syncLogin(Map<String, dynamic> request) => _unavailable;

  Map<String, dynamic> syncRegister(Map<String, dynamic> request) => _unavailable;

  bool get supportsBili => false;

  Map<String, dynamic> biliInvoke(String method, {Map<String, dynamic>? args}) => const <String, dynamic>{
        'ok': false,
        'result': null,
        'error': 'zt_core unavailable on web',
      };

  Map<String, dynamic> biliWbiSign(Map<String, dynamic> request) => _unavailable;

  Map<String, dynamic> biliParseBvid(String input) => _unavailable;

  bool get supportsBiliAudio => false;

  Map<String, dynamic> biliAudioRegister(Map<String, dynamic> request) => _unavailable;

  Map<String, dynamic> biliAudioUnregister(Map<String, dynamic> request) => _unavailable;

  Map<String, dynamic> biliAudioStart({int port = 0}) => _unavailable;

  Map<String, dynamic> biliAudioStop() => _unavailable;

  Map<String, dynamic> biliAudioStatus() => _unavailable;

  bool get supportsSources => false;

  Map<String, dynamic> sourcesInvoke(String method, {Map<String, dynamic>? args}) =>
      const <String, dynamic>{
        'ok': false,
        'result': null,
        'error': 'zt_core unavailable on web',
      };

  bool hostAllowed(String host) => false;
}
