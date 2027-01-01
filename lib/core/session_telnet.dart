// [INPUT]: TCP 字节、ANSI 编码偏好和 Telnet 回复回调。
// [OUTPUT]: 数据、记录结束、GMCP 载荷及字符集切换的有序事件。
// [POS]: 会话传输边界，断开时撤销导航并释放 Telnet 和 Evennia 观察状态。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'session.dart';

void _append<T>(List<T> list, T item, int capacity) {
  list.add(item);
  if (list.length > capacity) list.removeAt(0);
}

sealed class _TelnetEvent {
  const _TelnetEvent();
}

class _TelnetData extends _TelnetEvent {
  const _TelnetData(this.bytes);
  final List<int> bytes;
}

class _TelnetRecord extends _TelnetEvent {
  const _TelnetRecord();
}

class _TelnetGmcp extends _TelnetEvent {
  const _TelnetGmcp(this.bytes);
  final List<int> bytes;
}

class _TelnetEncoding extends _TelnetEvent {
  const _TelnetEncoding(this.encoding);
  final AnsiEncoding encoding;
}

enum _TelnetState { data, iac, negotiation, option, sub, subIac }

class _Telnet {
  _Telnet(this.reply, {required this.ansi, required this.preferredEncoding});

  static const _iac = 255, _will = 251, _wont = 252, _do = 253, _dont = 254;
  static const _sb = 250, _se = 240, _goAhead = 249, _endOfRecord = 239;
  static const _ttype = 24, _eor = 25, _naws = 31, _charset = 42, _gmcp = 201;
  static const _terminalColumns = 80, _terminalRows = 24;
  static const _ttable = [91, 84, 84, 65, 66, 76, 69, 93]; // [TTABLE]

  final void Function(List<int>) reply;
  final bool ansi;
  final AnsiEncoding preferredEncoding;
  final _remote = <int>{}, _local = <int>{};
  var _state = _TelnetState.data;
  var _verb = 0, _option = -1;
  var _sub = <int>[];
  var _discardSub = false;

  static List<int> escape(List<int> bytes) => bytes.contains(_iac)
      ? [
          for (final byte in bytes) ...[byte, if (byte == _iac) _iac],
        ]
      : bytes;

  Iterable<_TelnetEvent> read(List<int> chunk) sync* {
    if (_state == _TelnetState.data && !chunk.contains(_iac)) {
      if (chunk.isNotEmpty) {
        yield _TelnetData(chunk);
      }
      return;
    }
    var data = <int>[];
    for (final byte in chunk) {
      _TelnetEvent? event;
      switch (_state) {
        case _TelnetState.data:
          if (byte == _iac) {
            _state = _TelnetState.iac;
          } else {
            data.add(byte);
          }
        case _TelnetState.iac:
          if (byte == _iac) {
            data.add(byte);
          }
          event = _command(byte);
        case _TelnetState.negotiation:
          _state = _TelnetState.data;
          if (byte == _iac) {
            _state = _TelnetState.iac;
          } else {
            _negotiate(byte);
          }
        case _TelnetState.option:
          _option = byte;
          _discardSub = !_canReadSub(byte);
          _state = byte == _iac ? _TelnetState.subIac : _TelnetState.sub;
        case _TelnetState.sub:
          if (byte == _iac) {
            _state = _TelnetState.subIac;
          } else {
            _addSub(byte);
          }
        case _TelnetState.subIac:
          if (byte == _iac) {
            _addSub(byte);
            _state = _TelnetState.sub;
          } else {
            if (byte == _se) {
              if (!_discardSub) {
                if (_option == _charset && data.isNotEmpty) {
                  yield _TelnetData(data);
                  data = <int>[];
                }
                event = _readSub(_option, _sub);
              } else if (_option == _gmcp && _canReadSub(_option)) {
                event = const _TelnetGmcp([]);
              }
            }
            _sub = <int>[];
            _option = -1;
            // 截断帧若遇到新 IAC 命令，按新命令恢复。
            event ??= _command(byte);
            if (byte == _se) {
              _state = _TelnetState.data;
            }
          }
      }
      if (event != null) {
        if (data.isNotEmpty) {
          yield _TelnetData(data);
        }
        data = <int>[];
        yield event;
      }
    }
    if (data.isNotEmpty) {
      yield _TelnetData(data);
    }
  }

  _TelnetEvent? _command(int byte) {
    _state = switch (byte) {
      _sb => _TelnetState.option,
      >= _will && <= _dont => _TelnetState.negotiation,
      _ => _TelnetState.data,
    };
    _verb = byte;
    return ansi &&
            (byte == _goAhead || byte == _endOfRecord && _remote.contains(_eor))
        ? const _TelnetRecord()
        : null;
  }

  void _negotiate(int option) {
    switch (_verb) {
      case _will:
        if (ansi && const {_eor, _charset, _gmcp}.contains(option)) {
          if (_remote.add(option)) {
            reply([_iac, _do, option]);
          }
        } else {
          reply([_iac, _dont, option]);
        }
      case _do:
        if (ansi && const {_ttype, _naws, _charset, _gmcp}.contains(option)) {
          if (!_local.add(option)) {
            return;
          }
          reply([_iac, _will, option]);
          if (option == _naws) {
            _sendSub(_naws, [0, _terminalColumns, 0, _terminalRows]);
          }
        } else {
          reply([_iac, _wont, option]);
        }
      case _wont:
        if (_remote.remove(option)) {
          reply([_iac, _dont, option]);
        }
      case _dont:
        if (_local.remove(option)) {
          reply([_iac, _wont, option]);
        }
    }
  }

  bool _canReadSub(int option) =>
      ansi &&
      (switch (option) {
        _ttype => _local.contains(option),
        _charset ||
        _gmcp => _local.contains(option) || _remote.contains(option),
        _ => false,
      });

  void _addSub(int byte) {
    if (_discardSub) {
      return;
    }
    if (_sub.length == GmcpMessage.maxBytes) {
      _sub.clear();
      _discardSub = true;
    } else {
      _sub.add(byte);
    }
  }

  void _sendSub(int option, List<int> payload) =>
      reply([_iac, _sb, option, ...escape(payload), _iac, _se]);

  _TelnetEvent? _readSub(int option, List<int> payload) {
    if (option == _gmcp) {
      return _TelnetGmcp(payload);
    }
    if (option == _ttype && payload.length == 1 && payload.single == 1) {
      _sendSub(_ttype, [0, ...ascii.encode('ANSI')]);
    }
    if (option != _charset || payload.isEmpty || payload.first != 1) {
      return null;
    }
    final listStart =
        payload.length >= _ttable.length + 3 &&
            listEquals(payload.sublist(1, _ttable.length + 1), _ttable)
        ? _ttable.length + 2
        : 1;
    if (payload.length > listStart + 1 &&
        payload.sublist(listStart).every((byte) => byte >= 32 && byte <= 126)) {
      final separator = String.fromCharCode(payload[listStart]);
      for (final name
          in ascii.decode(payload.sublist(listStart + 1)).split(separator)) {
        final encoding = switch (name.toUpperCase()) {
          'UTF-8' || 'UTF8' => AnsiEncoding.utf8,
          'GBK' || 'CP936' => AnsiEncoding.gbk,
          'ISO-8859-1' || 'LATIN1' || 'LATIN-1' => AnsiEncoding.latin1,
          _ => null,
        };
        if (encoding != null &&
            (preferredEncoding == AnsiEncoding.auto ||
                preferredEncoding == encoding)) {
          _sendSub(_charset, [2, ...ascii.encode(name)]);
          return _TelnetEncoding(encoding);
        }
      }
    }
    _sendSub(_charset, const [3]);
    return null;
  }
}

// 同库扩展集中取消传输订阅和 ANSI 查询定时器。
extension _SessionTransportLifecycle on GameSession {
  void _closeTransport() {
    _gps?.detach();
    _gps = null;
    _gpsExits = _gpsDescription = false;
    _suspendAnsiTasks();
    _automation?.reset();
    _accountRequest++;
    needsCharacterName = false;
    _challengeVerified = false;
    _generation++;
    catalogLedger.clear();
    _signInTimeout?.cancel();
    unawaited(_incoming?.cancel());
    _incoming = null;
    _tcp?.destroy();
    _tcp = null;
    unawaited(_ws?.close());
    _ws = null;
    unawaited(_ansiIncoming?.cancel());
    _ansiIncoming = null;
    _ansiDecoder?.clear();
    _ansiTerminal?.clear();
    _ansiDecoder = null;
    _ansiTerminal = null;
    _ansiEncoding = null;
    _ansiSentEncoding = _ansiSentAccount = _ansiSentPassword =
        _ansiSentTakeover = false;
    _currentConnectionEntered = false;
    _gmcpState.clearActive();
    _evennia?.dispose();
    _evennia = null;
    _pkuxkx = null;
    _pkuxkxLogin.reset();
    _discardAnsiPartial();
    phase = SessionPhase.closed;
    panel = null;
    panelOutput = [];
    panelCommand = null;
    _lastCommand = null;
  }
}
