// [INPUT]: 协议适配器提交的真实编号、命令声明和参数来源。
// [OUTPUT]: 绑定候选操作与只读分页字段，换房保留已完成的来源链。
// [POS]: 共享交互契约；校验单条命令模板与无参数宏，不发送指令。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'message_regex.dart' show compileMessageRegex;
import 'ansi_command_macro.dart'
    show expandAnsiCommandMacro, hasAnsiCommandMacro;

enum CatalogSource { server, input, player, scene }

enum CatalogValue { text, identifier, integer }

bool _safeCatalogText(String text, int limit) =>
    text.isNotEmpty &&
    text.length <= limit &&
    !RegExp(r'[;\x00-\x1f\x7f]').hasMatch(text);

class CatalogEntry {
  CatalogEntry({
    required this.name,
    this.id,
    this.level,
    this.type = '',
    this.status = '',
    this.detail = '',
    this.price = '',
    this.count,
    Iterable<CatalogOperation> operations = const [],
  }) : operations = List.unmodifiable(operations) {
    if (name.isEmpty ||
        name.length > 256 ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(name) ||
        id != null && !_safeCatalogText(id!, 256) ||
        level != null && level! < 0 ||
        detail.length > 1024 * 1024 ||
        count != null && count! < 0) {
      throw const FormatException('目录项的名称、编号、等级或详情无效');
    }
  }

  final String name;
  final String? id;
  final int? level;
  final String type, status, detail, price;
  final int? count;
  final List<CatalogOperation> operations;
  CatalogEntry withOperations(Iterable<CatalogOperation> next) => CatalogEntry(
    name: name,
    id: id,
    level: level,
    type: type,
    status: status,
    detail: detail,
    price: price,
    count: count,
    operations: next,
  );
}

class CatalogParameter {
  CatalogParameter({
    required this.name,
    this.source = CatalogSource.input,
    this.kind = CatalogValue.text,
    this.catalogKey,
    this.query,
    this.optional = false,
    this.maximum,
    Iterable<CatalogEntry> choices = const [],
  }) : choices = List.unmodifiable(choices) {
    if (!RegExp(r'^[A-Za-z0-9_\u3400-\u9fff]{1,32}$').hasMatch(name) ||
        catalogKey != null && source != CatalogSource.server ||
        query != null &&
            (source != CatalogSource.server ||
                !_safeCatalogText(query!, 8192) ||
                query!.startsWith('_')) ||
        maximum != null && (kind != CatalogValue.integer || maximum! < 1) ||
        this.choices.length > 1200 ||
        this.choices.any((entry) => entry.id == null) ||
        this.choices.map((e) => e.id).toSet().length != this.choices.length) {
      throw FormatException('参数「$name」的来源或候选编号无效');
    }
  }

  final String name;
  final CatalogSource source;
  final CatalogValue kind;
  final String? catalogKey;
  final String? query;
  final bool optional;
  final int? maximum;
  final List<CatalogEntry> choices;

  String validate(String input, Iterable<CatalogEntry> candidates) {
    final value = input.trim();
    if (value.isEmpty && optional) return '';
    if (!_safeCatalogText(value, 256) ||
        RegExp(r'[{}<>]|\$txt#').hasMatch(value)) {
      throw FormatException('参数「$name」须为 1 至 256 字的单行值，不能含分号或占位符');
    }
    if (kind == CatalogValue.integer &&
        (!RegExp(r'^[0-9]{1,9}$').hasMatch(value) || int.parse(value) < 1)) {
      throw FormatException('参数「$name」须为 1 至 999999999 的整数');
    }
    if (maximum != null && int.parse(value) > maximum!) {
      throw FormatException('参数「$name」须为 1 至 $maximum 的整数');
    }
    if (kind == CatalogValue.identifier &&
        !RegExp(
          r'^[A-Za-z0-9_\u3400-\u9fff-]+(?: [A-Za-z0-9_\u3400-\u9fff-]+)*$',
        ).hasMatch(value)) {
      throw FormatException('参数「$name」须填写服务端编号或代号');
    }
    if (source == CatalogSource.server &&
        !candidates.any((e) => e.id == value)) {
      throw FormatException('参数「$name」不在当前服务器名册，请刷新后选择');
    }
    return value;
  }
}

class CatalogOperation {
  CatalogOperation({
    required this.label,
    required this.commandTemplate,
    this.confirm = false,
    this.confirmationPrompt,
    this.opensCatalog = false,
    this.sendsOnly = false,
    this.continuationLabel,
    this.repetition,
    Iterable<CatalogParameter> parameters = const [],
  }) : parameters = List.unmodifiable(parameters) {
    final tokens = _slots.allMatches(commandTemplate).map((m) => m[1]!).toSet();
    if (repetition != null) {
      if (!this.parameters.any(
            (p) =>
                p.name == repetition!.parameter &&
                p.kind == CatalogValue.integer,
          ) ||
          repetition!.success.isEmpty ||
          repetition!.success.length > 512) {
        throw const FormatException('逐次操作须声明整数次数参数及有界成功回执');
      }
      compileMessageRegex(repetition!.success);
      tokens.add(repetition!.parameter);
    }
    final names = this.parameters.map((p) => p.name).toSet();
    final macro =
        commandTemplate.contains(';') || hasAnsiCommandMacro(commandTemplate);
    final validMacro =
        macro &&
        this.parameters.isEmpty &&
        !commandTemplate.startsWith('_') &&
        !RegExp(r'[\x00-\x1f\x7f]').hasMatch(commandTemplate) &&
        _isValidCommandMacro(commandTemplate);
    if (sendsOnly && opensCatalog ||
        !_safeCatalogText(label, 128) ||
        confirmationPrompt != null &&
            (!confirm ||
                confirmationPrompt!.isEmpty ||
                confirmationPrompt!.length > 1024) ||
        !(validMacro || _safeCatalogText(commandTemplate, 8192)) ||
        commandTemplate.startsWith('_') ||
        this.parameters.length > 12 ||
        names.length != this.parameters.length ||
        tokens.length != names.length ||
        !tokens.containsAll(names) ||
        !validMacro &&
            commandTemplate.replaceAll(_slots, '').contains(RegExp(r'[{}]'))) {
      throw const FormatException('操作模板与参数必须一一对应，命令不能含控制字或分号');
    }
  }

  static bool _isValidCommandMacro(String command) {
    try {
      expandAnsiCommandMacro(command);
      return true;
    } on FormatException {
      return false;
    }
  }

  static final _slots = RegExp(r'\{([A-Za-z0-9_\u3400-\u9fff]{1,32})\}');
  final String label, commandTemplate;
  final bool confirm;
  final String? confirmationPrompt;
  final bool opensCatalog;
  final bool sendsOnly;
  final String? continuationLabel;
  final ({String parameter, String success})? repetition;
  final List<CatalogParameter> parameters;

  String resolve(
    Map<String, String> input, {
    Map<String, String> player = const {},
    Map<String, String> scene = const {},
    List<CatalogEntry> Function(String)? directory,
  }) {
    final names = parameters.map((p) => p.name).toSet();
    if (input.keys.any((key) => !names.contains(key))) {
      throw const FormatException('提交包含操作未声明的参数');
    }
    final values = <String, String>{};
    for (final p in parameters) {
      final provided = switch (p.source) {
        CatalogSource.player => player[p.name],
        CatalogSource.scene => scene[p.name],
        _ => input[p.name],
      };
      final candidates = p.catalogKey == null
          ? p.choices
          : directory?.call(p.catalogKey!) ?? const <CatalogEntry>[];
      values[p.name] = p.validate(provided ?? '', candidates);
    }
    return commandTemplate
        .replaceAllMapped(_slots, (match) => values[match[1]]!)
        .trim();
  }
}

class CatalogSnapshot {
  CatalogSnapshot({
    required this.title,
    required this.raw,
    Iterable<CatalogEntry> entries = const [],
    Iterable<CatalogOperation> operations = const [],
  }) : entries = List.unmodifiable(entries),
       operations = List.unmodifiable(operations) {
    if (title.isEmpty ||
        raw.length > 1024 * 1024 ||
        this.entries.length > 1200 ||
        this.entries.fold<int>(0, (n, e) => n + e.detail.length) >
            1024 * 1024) {
      throw const FormatException('目录题头为空或目录超过大小上限');
    }
    // 编号冲突时整张名册不产生可执行候选，原文由调用方保留。
    final ids = this.entries.map((e) => e.id).whereType<String>();
    if (ids.toSet().length != ids.length) {
      throw const FormatException('服务器名册含重复编号，禁止选择歧义对象');
    }
  }

  final String title, raw;
  final List<CatalogEntry> entries;
  final List<CatalogOperation> operations;
}

enum CatalogResult { reading, complete, failed }

class CatalogRequest {
  CatalogRequest._(
    this.id,
    this.query,
    this.objectId,
    this._key,
    this._parent,
    this.selection,
  ) : rootQuery = _parent?.rootQuery ?? query;
  final int id;
  final String query;
  final String rootQuery;
  final String _key;
  final CatalogRequest? _parent;
  final String? objectId;
  final CatalogOperation? selection;
  CatalogResult _result = CatalogResult.reading;
  String? _failure;
  CatalogResult get result => _result;
  String? get failure => _failure;
}

class CatalogLedger {
  CatalogLedger({String Function(String)? identityOf})
    : _identityOf = identityOf ?? _literal;
  static String _literal(String query) => query;
  static const _directoryLimit = 64;
  final String Function(String) _identityOf;
  int _next = 0;
  String _scope = '';
  int _scene = -1;
  final _requests = <String, CatalogRequest>{};
  final _snapshots = <CatalogRequest, CatalogSnapshot>{};
  final _children = <CatalogRequest, Set<CatalogRequest>>{};

  void synchronize(
    String connectionScope,
    int scene, {
    CatalogRequest? retain,
    Map<String, int> formVersions = const {},
  }) {
    if (_scope == connectionScope && _scene == scene) return;
    if (_scope == connectionScope &&
        retain != null &&
        current(retain) &&
        retain.result == CatalogResult.complete) {
      final kept = <CatalogRequest>{};
      void keepChain(CatalogRequest? item) {
        while (item != null && kept.add(item)) {
          item = item._parent;
        }
      }

      keepChain(retain);
      for (final version in formVersions.entries) {
        final candidate = _requests[version.key];
        if (candidate?.id == version.value && _snapshots.containsKey(candidate))
          keepChain(candidate);
      }
      _requests.removeWhere((_, request) => !kept.contains(request));
      _snapshots.removeWhere((request, _) => !kept.contains(request));
      _children.removeWhere((request, children) {
        children.retainAll(kept);
        return !kept.contains(request) || children.isEmpty;
      });
    } else {
      clear();
    }
    _scope = connectionScope;
    _scene = scene;
  }

  CatalogRequest begin(
    String query, {
    String? objectId,
    CatalogRequest? origin,
    CatalogOperation? selection,
  }) {
    if (_scope.isEmpty) throw StateError('目录未绑定连接和场景，请先读取当前场景');
    if (!_safeCatalogText(query, 8192) ||
        query.trim().isEmpty ||
        objectId != null && !_safeCatalogText(objectId, 256)) {
      throw const FormatException('目录查询或对象编号无效，请使用服务端提供的单行值');
    }
    if (origin != null && !current(origin)) {
      throw StateError('来源目录已失效，不能派生对象操作');
    }
    final key = _identityOf(query);
    final previous = _requests[key];
    var parent = origin;
    var target = objectId ?? origin?.objectId;
    if (previous != null) {
      // 来源代次沿父链递减，低于目标代次后无需继续查找。
      for (
        var source = origin;
        source != null && source.id >= previous.id;
        source = source._parent
      ) {
        if (identical(source, previous)) {
          // 分页、确认和别名刷新替换已有代次，并继承该代次的来源。
          parent = previous._parent;
          target = objectId ?? previous.objectId;
          break;
        }
      }
      retire(previous);
    }
    final request = CatalogRequest._(
      ++_next,
      query,
      target,
      key,
      parent,
      selection,
    );
    _requests[key] = request;
    if (parent != null) (_children[parent] ??= {}).add(request);
    return request;
  }

  bool current(CatalogRequest request) =>
      identical(_requests[request._key], request);

  void complete(CatalogRequest request, [CatalogSnapshot? snapshot]) {
    if (!current(request) || request.result != CatalogResult.reading) {
      throw StateError('目录请求 ${request.id} 已失效，拒绝提交旧回包');
    }
    if (snapshot != null) {
      if (_snapshots.length >= _directoryLimit) {
        throw const FormatException(
          '本场景已有 $_directoryLimit 份结构化目录，切换场景后可再次读取。',
        );
      }
      _snapshots[request] = snapshot;
    }
    request._result = CatalogResult.complete;
  }

  bool attachPageFields(CatalogRequest request, CatalogSnapshot page) {
    final original = _snapshots[request];
    if (!current(request) ||
        request.result != CatalogResult.complete ||
        original == null ||
        original.raw != page.raw ||
        original.title != page.title ||
        original.entries.isNotEmpty ||
        original.operations.isNotEmpty ||
        page.operations.isNotEmpty ||
        page.entries.any(
          (field) => field.id != null || field.operations.isNotEmpty,
        )) {
      return false;
    }
    _snapshots[request] = page;
    return true;
  }

  CatalogSnapshot snapshot(CatalogRequest request) {
    if (!current(request) || request.result != CatalogResult.complete) {
      throw StateError('目录请求 ${request.id} 未完成或已失效，请重新读取');
    }
    return _snapshots[request] ??
        (throw StateError('请求 ${request.id} 只保留动作回执身份'));
  }

  List<CatalogEntry> entries(String query) =>
      _snapshots[_requests[_identityOf(query)]]?.entries ?? const [];

  Map<String, int> versions(Iterable<String> queries) => {
    for (final key in queries.map(_identityOf)) key: _requests[key]?.id ?? -1,
  };

  bool unchanged(Map<String, int> expected) => expected.entries.every((e) {
    final request = _requests[e.key];
    return request?.id == e.value && _snapshots.containsKey(request);
  });

  void releaseReceipt(CatalogRequest request) {
    if (request.result == CatalogResult.complete &&
        !_snapshots.containsKey(request) &&
        !_children.containsKey(request)) {
      retire(request);
    }
  }

  void retire(CatalogRequest request) {
    if (!current(request)) return;
    final siblings = _children[request._parent];
    if (siblings != null) {
      siblings.remove(request);
      if (siblings.isEmpty) _children.remove(request._parent);
    }
    final branch = [request];
    while (branch.isNotEmpty) {
      final next = branch.removeLast();
      _requests.remove(next._key);
      _snapshots.remove(next);
      final children = _children.remove(next);
      if (children != null) branch.addAll(children);
    }
  }

  void fail(CatalogRequest request, String reason) {
    if (!current(request)) return;
    retire(request);
    request._result = CatalogResult.failed;
    request._failure = reason;
  }

  void clear() {
    _scope = '';
    _requests.clear();
    _snapshots.clear();
    _children.clear();
  }
}
