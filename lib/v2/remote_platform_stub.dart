import 'remote_common.dart';
import 'session.dart';

class MudRemoteAccessServiceImpl implements MudRemoteAccessService {
  MudRemoteAccessServiceImpl(this.registry);

  final MudSessionRegistry registry;

  @override
  bool get isRunning => false;

  @override
  MudRemoteAccessInfo? get info => null;

  @override
  Stream<MudRemoteAccessInfo?> get changes => const Stream.empty();

  @override
  List<MudRemoteClientInfo> get clients => const [];

  @override
  Future<MudRemoteAccessInfo> start({int port = 0}) async {
    throw UnsupportedError('浏览器端不能启动本地远程网关');
  }

  @override
  Future<void> stop() async {}

  @override
  Future<MudRemoteAccessInfo?> refreshToken() async => null;

  @override
  Future<void> disconnectAllClients() async {}
}

MudRemoteAccessService createMudRemoteAccessService(
  MudSessionRegistry registry, {
  MudRemoteCommandHandler? commandHandler,
}) => MudRemoteAccessServiceImpl(registry);
