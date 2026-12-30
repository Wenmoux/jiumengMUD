class MudRemoteAccessInfo {
  const MudRemoteAccessInfo({
    required this.localPort,
    required this.token,
    this.publicUrl,
    this.tunnelError,
  });

  final int localPort;
  final String token;
  final String? publicUrl;
  final String? tunnelError;

  String get localUrl => 'http://127.0.0.1:$localPort/?token=$token';

  String get url => publicUrl == null ? localUrl : '$publicUrl/?token=$token';
}

class MudRemoteClientInfo {
  const MudRemoteClientInfo({
    required this.id,
    required this.address,
    required this.connectedAt,
  });

  final String id;
  final String address;
  final DateTime connectedAt;
}

typedef MudRemoteCommandHandler = Future<void> Function(
  String sessionId,
  String command,
);

abstract interface class MudRemoteAccessService {
  bool get isRunning;

  MudRemoteAccessInfo? get info;

  Stream<MudRemoteAccessInfo?> get changes;

  List<MudRemoteClientInfo> get clients;

  Future<MudRemoteAccessInfo> start({int port = 0});

  Future<void> stop();

  Future<MudRemoteAccessInfo?> refreshToken();

  Future<void> disconnectAllClients();
}
