// [INPUT]: 商人查询模板、栏目菜单、普通货单、编号现货单和货品价格表。
// [OUTPUT]: 商品目录、已知购买操作、分类分页按钮与 merchantItems 货单快照。
// [POS]: ANSI 交易适配器。共享目录与 GPS 读取同一套商品事实。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import '../models.dart';
import '../ansi_adapter_rules.dart';
import 'ansi_actor.dart';

class AnsiCommerce {
  static final _sgr = RegExp(r'\x1b\[[0-9;]*m');
  static const _quantity = r'[零〇一二两三四五六七八九十百千万亿\d]+';
  static const _coin = '$_quantity(?:两黄金|两银子|两白银|文铜钱|文钱)';
  static const _money = '$_coin(?:又?$_coin){0,2}';
  static const _productId = r'[A-Za-z][A-Za-z0-9_-]*(?: [A-Za-z0-9_-]+){0,3}';
  static const _stock = '$_quantity[\u4e00-\u9fff]{1,3}';
  static final _priced = RegExp(
    '^(.+?)\\(($_productId)\\)'
    '\\s*[：:]\\s*($_money)'
    '(?:\\s*[：:]\\s*(还剩$_stock))?\$',
  );
  static final _offerHeader = RegExp(r'^[^：:]{1,100}目前出售以下物品[：:]$');
  static final _offer = RegExp(
    r'^[（(]\s*([1-9]\d{0,5})\s*[）)]\s*([^()（）]{1,100}?)\s*'
    '[（(]($_productId)[）)]\\s*[：:]\\s*'
    '(每[\u3400-\u9fff]{1,3}?$_money)\\s*'
    '[（(](现货(?:大量供应|$_stock))[）)]\$',
  );
  static final _soldOut = RegExp(r'^(?:还剩|现货)[零〇0]');
  static final _priceHeader = RegExp(r'^\|-+\|\s*货品价格表\s*\|-+\|$');
  static final _priceDivider = RegExp(r'^\|-+\|-+\|-+\|$');
  static final _priceFooter = RegExp(r'^\|-+\|$');
  static final _priceRow = RegExp(
    r'^\|\s*([1-9]\d{0,5})\s*『([^『』|\s]{1,64})』'
    '\\(($_productId)\\)\\s+($_money)\\s+($_stock)\\s*\\|\$',
  );

  static String plain(String value) => value.replaceAll(_sgr, '').trim();
  static bool validQuery(String query) =>
      RegExp(r'^shop(?: (?:[1-8]|next|prev|help))?$').hasMatch(query) ||
      query == 'list' ||
      AnsiActor.targetOf(query, {'list'}) != null;

  static bool validParameter(String value) =>
      RegExp(r'^[A-Za-z\u3400-\u9fff][A-Za-z0-9_\-\u3400-\u9fff]{0,63}$')
          .hasMatch(value);

  static bool validPurchase(String order, {bool template = false}) {
    if (order.length > 240) return false;
    if (template && order.endsWith(' {参数}')) {
      order = '${order.substring(0, order.length - 4)}value';
    }
    return RegExp(
      r'^(?:shop buy [A-Za-z0-9_-]+(?: [A-Za-z0-9_\-\u3400-\u9fff]+){0,3}'
      r'|buy [A-Za-z][A-Za-z0-9_-]*(?: [A-Za-z0-9_-]+){0,7})$',
    ).hasMatch(order);
  }

  static ({String title, List<GameEvent> events, List<GameAction> navigation})?
  read(String query, String source, {AnsiActorQueries? queries}) {
    final seller = queries?.seller(query);
    if (seller != null && !AnsiActor.validTarget(seller)) return null;
    if (seller == null && !validQuery(query)) return null;
    final rows = source.split('\n');
    final lines = rows.map(plain).toList();
    if (seller != null || query == 'list' || query.startsWith('list ')) {
      return _merchant(query, source, lines, seller, queries);
    }
    final menu = lines.where((s) => RegExp(r'^\[1\].*\[8\]').hasMatch(s));
    if (menu.isEmpty) return null;
    final categories = [
      for (final match in RegExp(
        r'\[([1-8])\]\s*([^\[]+)',
      ).allMatches(menu.first))
        _action('category-${match[1]}', match[2]!.trim(), 'shop ${match[1]}'),
    ];
    final title =
        lines
            .map((s) => RegExp(r'^【栏目[1-8]：([^】]+)】$').firstMatch(s)?[1])
            .whereType<String>()
            .firstOrNull ??
        '随身商店';
    final template =
        lines
            .where((s) => s.startsWith('购买命令：') || s.startsWith('购买命令:'))
            .map((s) => s.replaceFirst(RegExp(r'^购买命令[：:]\s*'), ''))
            .firstOrNull ??
        '';
    final products = <_ShopProduct>[];
    String groupPrice = '';
    _ShopProduct? current;
    for (final line in lines) {
      if (RegExp(r'^─{2,}').hasMatch(line)) {
        groupPrice = RegExp(r'（([^）]+)）').firstMatch(line)?[1] ?? '';
        current = null;
        continue;
      }
      var match = RegExp(
        r'^(?:\d+\.\s*)?(.+?)\s+ID:\s*([a-z][a-z0-9_]{0,63})(?:\s+(\d+充值币))?$',
      ).firstMatch(line);
      String? name, id, price, description;
      if (match != null) {
        name = match[1];
        id = match[2];
        price = match[3] ?? groupPrice;
      } else {
        match = RegExp(
          r'^\d+\.\s*(.+?)\(([a-z][a-z0-9_]{0,63})\)\s+(\d+币(?:/件)?)(?:\s+(.+))?$',
        ).firstMatch(line);
        if (match != null) {
          name = match[1];
          id = match[2];
          price = match[3];
          description = match[4];
        } else {
          match = RegExp(r'^(\d{1,2})号\s+(.+?)\s+(\d+充值币)$').firstMatch(line);
          if (match != null) {
            id = match[1];
            name = match[2];
            price = match[3];
          }
        }
      }
      if (name != null && id != null) {
        current = _ShopProduct(name.trim(), id, price ?? '', description ?? '');
        products.add(current);
      } else if (current != null &&
          line.isNotEmpty &&
          !RegExp(r'^(?:购买命令|例如|第\s*\d+/|\[1\]|>)').hasMatch(line) &&
          current.description.length + line.length < 2400) {
        current.description = '${current.description}\n$line'.trim();
      } else {
        current = null;
      }
    }
    for (final product in products) {
      final slotLine = product.description
          .split('\n')
          .where((s) => RegExp(r'^(?:专属武器|其他部位)[：:]').hasMatch(s));
      final choices = <({String name, String id})>[
        for (final line in slotLine)
          for (final match in RegExp(
            r'([^\s：:()]+)\(([a-z][a-z0-9_-]*)\)',
          ).allMatches(line))
            (name: match[1]!, id: match[2]!),
      ];
      if (choices.isEmpty) {
        final params = RegExp(r'\[参数[：:]\s*([^\]]+)\]')
            .firstMatch(product.description)?[1];
        final tokens = params
            ?.split(RegExp(r'[/|,、]'))
            .map((s) => s.trim())
            .toList();
        if (tokens != null &&
            tokens.isNotEmpty &&
            tokens.every(validParameter)) {
          choices.addAll(tokens.map((token) => (name: token, id: token)));
        }
      }
      final purchase = _purchase(template, product);
      product.operations = _purchaseOperations(purchase, choices);
    }
    final pageLine = lines
        .where((s) => RegExp(r'第\s*\d+/\d+\s*页').hasMatch(s))
        .firstOrNull;
    final page = pageLine == null
        ? null
        : RegExp(r'第\s*(\d+)/(\d+)\s*页').firstMatch(pageLine);
    final navigation = <GameAction>[
      if (page != null) ...[
        _action(
          'prev',
          '上一页',
          pageLine!.contains('[shop prev]') ? 'shop prev' : '',
        ),
        GameAction(key: 'page', label: '${page[1]}/${page[2]}', command: ''),
        _action(
          'next',
          '下一页',
          pageLine.contains('[shop next]') ? 'shop next' : '',
        ),
      ],
    ];
    final summary =
        lines.where((s) => RegExp(r'^当前.+余额[：:]').hasMatch(s)).firstOrNull ??
        '';
    return (
      title: title,
      events: _events(
        title,
        products.isEmpty ? source : '$summary\n选择商品查看说明与购买。',
        products,
        categories,
        source,
        navigation,
      ),
      navigation: navigation,
    );
  }

  static String _purchase(String template, _ShopProduct product) {
    if (!template.startsWith('shop buy ')) return '';
    var result = template.replaceAllMapped(
      RegExp(r'<(?:套装ID|宝石ID|商品ID|编号|武器类型)>'),
      (_) => product.id,
    );
    final enumeration = RegExp(r'<([a-z]+(?:\|[a-z]+)+)>').firstMatch(result);
    if (enumeration != null) {
      final token = product.id.split('_').last;
      if (!enumeration[1]!.split('|').contains(token)) return '';
      result = result.replaceFirst(enumeration[0]!, token);
    }
    result = result
        .replaceAll('<部位>', '{参数}')
        .replaceAll(
          '[类型参数]',
          product.description.contains('[参数:') ||
                  product.description.contains('[参数：')
              ? '{参数}'
              : '',
        )
        .trim();
    if (result == template && result.split(' ').last != product.id) return '';
    return validPurchase(result, template: true) ? result : '';
  }

  static List<({String id, String name, String price, String stock})>
  merchantItems(String query, String source, AnsiActorQueries queries) {
    if (queries.seller(query) == null) return const [];
    final catalog = read(query, source, queries: queries)?.events.first.catalog;
    if (catalog == null) return const [];
    return [
      for (final entry in catalog.entries)
        if (entry.id case final String id)
          (id: id, name: entry.name, price: entry.price, stock: entry.status),
    ];
  }

  static List<_ShopProduct> _priceTable(List<String> lines, int start) {
    if (start + 1 >= lines.length ||
        !_priceDivider.hasMatch(lines[start + 1])) {
      return const [];
    }
    final products = <_ShopProduct>[];
    for (final row in lines.skip(start + 2)) {
      if (_priceFooter.hasMatch(row)) return products;
      final match = _priceRow.firstMatch(row);
      if (match == null || int.parse(match[1]!) != products.length + 1) {
        return const [];
      }
      final stock = match[5]!;
      products.add(
        _ShopProduct(match[2]!, match[3]!, match[4]!, '库存：$stock')
          ..status = stock,
      );
    }
    return const [];
  }

  static List<_ShopProduct> _ordinaryList(
    List<String> lines,
    int start,
    String? merchant,
  ) {
    final products = <_ShopProduct>[];
    final offers = _offerHeader.hasMatch(lines[start]);
    for (final row in lines.skip(start + 1)) {
      if (row.isEmpty) continue;
      final _ShopProduct product;
      final bool directBuy;
      if (offers) {
        if (RegExp(r'^[-─━]{3,}$').hasMatch(row)) continue;
        final match = _offer.firstMatch(row);
        if (match == null) {
          if (RegExp(r'^[（(]\s*\d').hasMatch(row)) return const [];
          break;
        }
        if (int.parse(match[1]!) != products.length + 1) return const [];
        product = _ShopProduct(match[2]!, match[3]!, match[4]!, match[5]!);
        directBuy = false;
      } else {
        final line = row.replaceFirst(RegExp(r'^[1-9]\d{0,5}\s+'), '');
        final match = _priced.firstMatch(line);
        if (match == null) break;
        product = _ShopProduct(match[1]!, match[2]!, match[3]!, match[4] ?? '');
        directBuy = line != row && product.description.isNotEmpty;
      }
      final stock = product.description;
      product.status = stock;
      final purchase = _soldOut.hasMatch(stock)
          ? ''
          : merchant != null
          ? 'buy ${product.id} from $merchant'
          : directBuy
          ? 'buy ${product.id}'
          : '';
      product.operations = _purchaseOperations(purchase, const []);
      products.add(product);
    }
    return products;
  }

  static ({String title, List<GameEvent> events, List<GameAction> navigation})?
  _merchant(
    String query,
    String source,
    List<String> lines,
    String? seller,
    AnsiActorQueries? queries,
  ) {
    bool isListHeader(String line) =>
        line == '你可以购买下列这些东西：' || _offerHeader.hasMatch(line);
    final start = lines.indexWhere(isListHeader);
    final table = lines.indexWhere(_priceHeader.hasMatch);
    if (start < 0 && table < 0) return null;
    if (start >= 0 && lines.indexWhere(isListHeader, start + 1) >= 0 ||
        table >= 0 &&
            (start >= 0 ||
                lines.indexWhere(_priceHeader.hasMatch, table + 1) >= 0)) {
      return null;
    }
    final merchant = seller ?? AnsiActor.targetOf(query, {'list'});
    final products = table >= 0
        ? _priceTable(lines, table)
        : _ordinaryList(lines, start, merchant);
    if (products.isEmpty) return null;
    const title = '商人物品';
    return (
      title: title,
      events: _events(
        title,
        merchant == null
            ? '选择商品查看价格；未指定店主时可先选择店主。'
            : table >= 0
            ? '店主：$merchant\n选择商品查看价格和库存。'
            : '店主：$merchant\n选择商品查看价格并购买。',
        products,
        [
          _action('refresh', '刷新货单', query),
          if (merchant == null)
            GameAction(
              key: 'merchant',
              label: '选择店主',
              command: '',
              operation: CatalogOperation(
                label: '选择店主',
                commandTemplate: queries?.goods('{店主}') ?? 'list {店主}',
                parameters: [
                  CatalogParameter(
                    name: '店主',
                    source: CatalogSource.server,
                    kind: CatalogValue.identifier,
                    catalogKey: '_scene_objects',
                  ),
                ],
              ),
            ),
        ],
        source,
        const [],
      ),
      navigation: const [],
    );
  }

  static GameAction _action(String key, String label, String command) =>
      GameAction(
        key: key,
        label: label,
        command: command,
        operation: command.isEmpty
            ? null
            : CatalogOperation(
                label: label,
                commandTemplate: command,
                opensCatalog: true,
              ),
      );

  static List<CatalogOperation> _purchaseOperations(
    String command,
    List<({String name, String id})> choices,
  ) {
    if (command.isEmpty) return const [];
    if (!command.contains('{参数}')) {
      return [CatalogOperation(label: '购买1件', commandTemplate: command)];
    }
    final seen = <String>{};
    if (choices.isNotEmpty) {
      return [
        for (final choice in choices)
          if (seen.add(choice.id))
            CatalogOperation(
              label: '购买${choice.name}',
              commandTemplate: command.replaceFirst('{参数}', choice.id),
            ),
      ];
    }
    return [
      CatalogOperation(
        label: '填写购买参数',
        commandTemplate: command,
        parameters: [
          CatalogParameter(name: '参数', kind: CatalogValue.identifier),
        ],
      ),
    ];
  }

  static List<GameEvent> _events(
    String title,
    String copy,
    List<_ShopProduct> products,
    List<GameAction> categories,
    String source,
    List<GameAction> navigation,
  ) {
    final counts = <String, int>{};
    for (final product in products) {
      counts.update(product.id.toLowerCase(), (n) => n + 1, ifAbsent: () => 1);
    }
    final entries = [
      for (final product in products)
        CatalogEntry(
          name: product.name,
          id: counts[product.id.toLowerCase()] == 1 ? product.id : null,
          type: title,
          price: product.price,
          status: product.status,
          count: _soldOut.hasMatch(product.status)
              ? 0
              : int.tryParse(
                  RegExp(r'^(?:还剩|现货)([0-9]+)')
                          .firstMatch(product.status)?[1] ??
                      '',
                ),
          detail:
              '${product.name}(${product.id})\n价格：${product.price}\n${product.description}'
              '${counts[product.id.toLowerCase()] == 1 ? '' : '\n货品编号不唯一，请核对原始货单。'}',
          operations: counts[product.id.toLowerCase()] == 1
              ? product.operations
              : const [],
        ),
    ];
    final catalog = CatalogSnapshot(
      title: title,
      raw: source,
      entries: entries,
      operations: [
        for (final action in [...categories, ...navigation]) ?action.operation,
      ],
    );
    return [
      GameEvent(
        EventKind.panel,
        '$title\n$copy',
        panelPart: PanelPart.body,
        catalog: catalog,
      ),
      if (categories.isNotEmpty)
        GameEvent(
          EventKind.panel,
          '',
          panelPart: PanelPart.primaryActions,
          columns: 4,
          actions: categories,
        ),
      if (products.isNotEmpty)
        GameEvent(
          EventKind.panel,
          '',
          panelPart: PanelPart.secondaryActions,
          columns: 4,
          actions: [
            for (var i = 0; i < entries.length; i++)
              GameAction(
                key: 'product-$i',
                label: entries[i].name,
                subtitle: entries[i].price,
                command: '',
                entry: entries[i],
              ),
          ],
        ),
    ];
  }
}

class _ShopProduct {
  _ShopProduct(this.name, this.id, this.price, this.description);
  final String name, id, price;
  String description;
  String status = '';
  List<CatalogOperation> operations = const [];
}
