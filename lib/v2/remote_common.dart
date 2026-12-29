import 'session.dart';

class MudRemoteAccessInfo {
  const MudRemoteAccessInfo({
    required this.localPort,
    required this.token,
    this.publicUrl,
  });

  final int localPort;
  final String token;
  final String? publicUrl;

  String get localUrl => 'http://127.0.0.1:$localPort/?token=$token';

  String get url => publicUrl == null
      ? localUrl
      : '$publicUrl/?token=$token';
}

abstract interface class MudRemoteAccessService {
  bool get isRunning;

  MudRemoteAccessInfo? get info;

  Future<MudRemoteAccessInfo> start({int port = 0});

  Future<void> stop();
}
