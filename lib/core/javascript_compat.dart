// [INPUT]: 脚本私有引擎、包内依赖和宿主效果回调。
// [OUTPUT]: javascriptCompatibility，提供原脚本闭包、异步回调和有界宿主契约。
// [POS]: 通用JavaScript运行时的内存引导，宿主负责原生中断和引擎释放。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

const javascriptCompatibility = r'''
/*
 * [INPUT]: __hostEffect receives serializable effects from a dedicated JS engine.
 * [OUTPUT]: sys/com/my and bounded __sysHost ingress, callbacks and cancellation.
 * [POS]: In-memory compatibility bootstrap; native engine close bounds arbitrary script loops.
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
(function (root) {
  'use strict';
  if (typeof root.__hostEffect !== 'function') throw new TypeError('__hostEffect is required');
  const emit = root.__hostEffect;
  const dictionary = () => Object.create(null);
  const limits = Object.freeze({
    source: 256 * 1024, value: 8192, name: 256, rules: 2048, listeners: 512,
    timers: 256, pending: 512, history: 100, historyCharacters: 256 * 1024,
    effects: 512, effectCharacters: 256 * 1024, commands: 512,
    depth: 64, matches: 512, definitions: 1024 * 1024, structure: 64 * 1024
  });
  let active = true;
  let faulted = false;
  let entryDepth = 0, callDepth = 0;
  let effectCount = 0, effectCharacters = 0, commandCount = 0, budgetFailed = false;
  let serial = 0;
  let status = {};
  let gps = {};
  const timers = new Map();
  const pending = new Set();
  const definitions = dictionary();
  const unsupportedDefinitions = dictionary();
  const sys = root.sys = {
    vars: {
      plugins: dictionary(), _aliases: dictionary(), _actions: dictionary(),
      _actions_or_and: dictionary(), _onsends: dictionary(), _onreceives: dictionary(),
      _ongmcps: dictionary(), _actiononceflags: dictionary(),
      receive_raw_data: [], receive_clean_data: []
    },
    _timers: new Set(), id: '', name: ''
  };
  const com = root.com = { vars: dictionary() };
  const my = root.my = { vars: dictionary() };

  function resource(label) {
    const error = new RangeError('脚本资源超过上限：' + label);
    error.code = 'resource_limit';
    return error;
  }
  function checkedText(value, maximum, label) {
    if (typeof value !== 'string') throw new TypeError(label + '需要文字');
    if (value.length > maximum) throw resource(label);
    return value;
  }
  function serialized(value, maximum, label) {
    const encoded = JSON.stringify(value);
    if (encoded === undefined) throw new TypeError(label + '需要可序列化数据');
    if (encoded.length > maximum) throw resource(label);
    return encoded;
  }
  function effect(value) {
    if (!active || budgetFailed) return;
    const encoded = serialized(value, limits.structure, '宿主效果');
    if (effectCount >= limits.effects - 1 || effectCharacters + encoded.length > limits.effectCharacters - 1024) {
      budgetFailed = faulted = true;
      emit({ kind: 'diagnostic', context: '宿主效果', message: '脚本资源超过上限：宿主效果', fatal: true, code: 'resource_limit' });
      throw resource('宿主效果');
    }
    effectCount++;
    effectCharacters += encoded.length;
    emit(JSON.parse(encoded));
  }
  function diagnostic(error, context) {
    if (!active && error && error.name === 'AbortError') return;
    if (error && error.code === 'resource_limit') faulted = true;
    effect({ kind: 'diagnostic', context: String(context || '').slice(0, limits.name),
      message: String(error && error.message || error).slice(0, limits.value),
      fatal: !!(error && error.code === 'resource_limit'), code: error && error.code });
  }
  function entry(context, action, allowFaulted = false) {
    if (!active || (faulted && !allowFaulted)) return false;
    if (entryDepth++ === 0) {
      effectCount = effectCharacters = commandCount = 0;
      budgetFailed = false;
    }
    try {
      if (entryDepth > limits.depth) throw resource('宿主入口递归');
      return action();
    }
    catch (error) { diagnostic(error, context); throw error; }
    finally { entryDepth--; }
  }
  function abortError() { const e = new Error('Script stopped'); e.name = 'AbortError'; return e; }
  function run(command, args = [], context = 'callback', depth = 0) {
    if (!active || faulted) return;
    callDepth++;
    try {
      if (callDepth > limits.depth) throw resource('同步回调递归');
      let wrappers = 0;
      while (command && command.options) {
        if (++wrappers > limits.depth) throw resource('命令包装递归');
        if (!command.options.enable) return;
        command = command.cmd;
      }
      if (typeof command === 'string') return parseCommand(command, args, depth);
      if (typeof command !== 'function') throw new TypeError('Expected command or function');
      if (pending.size >= limits.pending) throw resource('异步回调');
      const result = command(args);
      if (!result || typeof result.then !== 'function') return result;
      const tracked = Promise.resolve(result).catch(e => diagnostic(e, context));
      pending.add(tracked);
      tracked.then(() => pending.delete(tracked));
      return tracked;
    } catch (e) { diagnostic(e, context); }
    finally { callDepth--; }
  }
  function splitCommands(text) {
    const result = [];
    let part = '', quote = '';
    for (let i = 0; i < text.length; i++) {
      const c = text[i];
      if (c === '\\' && quote && i + 1 < text.length) { part += c + text[++i]; continue; }
      if (quote && c === quote) quote = '';
      else if (!quote && (c === '"' || c === "'")) quote = c;
      if (c === ';' && !quote) {
        if (part.trim()) result.push(part.trim());
        if (result.length > limits.commands) throw resource('命令段数');
        part = '';
      }
      else part += c;
    }
    if (part.trim()) result.push(part.trim());
    if (result.length > limits.commands) throw resource('命令段数');
    return result;
  }
  function parseCommand(text, args, depth) {
    checkedText(text, limits.value, '命令文字');
    if (depth > limits.depth) throw resource('别名递归');
    if (text.trim().startsWith('##')) {
      return run((0, eval)(`(function(){${text.trim().slice(2)}\n})`), [], 'inline script');
    }
    for (const command of splitCommands(text)) {
      if (!active || faulted) break;
      if (++commandCount > limits.commands) throw resource('命令展开');
      const words = command.split(/\s+/);
      const alias = sys.vars._aliases[words[0]];
      if (alias && alias.options.enable) run(alias, words.slice(1), 'alias ' + words[0], depth + 1);
      else sys._send(command.replace(/\$(\d+)/g, (all, index) => {
        if (!args.length) return '';
        const value = args[Number(index) - 1];
        return value === undefined ? all : String(value || '');
      }));
    }
  }
  function validateCommand(cmd) {
    if (typeof cmd !== 'string' && typeof cmd !== 'function') throw new TypeError('Invalid command');
    checkedText(typeof cmd === 'string' ? cmd : Function.prototype.toString.call(cmd),
      typeof cmd === 'string' ? limits.value : limits.source, '规则命令');
  }
  function validName(name) {
    checkedText(name, limits.name, '规则名称');
    if (!name) throw new TypeError('Rule name is required');
  }
  function reserve(table, name, tableNames, maximum, label) {
    if (Object.prototype.hasOwnProperty.call(table, name)) return;
    const count = tableNames.reduce((n, key) => n + Object.keys(sys.vars[key]).length, 0);
    if (count >= maximum) throw resource(label);
  }
  function register(table, name, reg, cmd, isRaw = false, orand) {
    if (!active || faulted) throw abortError();
    validName(name);
    validateCommand(cmd);
    if (reg !== undefined) {
      const regs = Array.isArray(reg) ? reg : [reg];
      if (!regs.length || regs.some(r => typeof r !== 'string' && !(r instanceof RegExp))) {
        throw new TypeError('Expected text or regular expression');
      }
      if (regs.length > limits.history) throw resource('规则模式数量');
      for (const r of regs) checkedText(typeof r === 'string' ? r : r.source, limits.value, '规则模式');
    }
    if (orand !== undefined && !['or', 'and'].includes(orand)) throw new TypeError('Invalid match mode');
    reserve(table, name, ['_aliases', '_actions', '_actions_or_and'], limits.rules, '规则数量');
    table[name] = { reg, cmd, options: {
      id: name, enable: true, isRaw: !!isRaw, orand,
      type: typeof cmd === 'string' ? 'string' : cmd.constructor.name === 'AsyncFunction' ? 'asyncFunction' : 'function'
    } };
    return name;
  }
  sys.alias = (name, cmd) => register(sys.vars._aliases, name, undefined, cmd);
  sys.action = (name, reg, cmd, isRaw = false) => register(sys.vars._actions, name, reg, cmd, isRaw);
  sys.actions = (name, regs, cmd, isRaw = false, orand = 'or') => {
    if (!Array.isArray(regs)) throw new TypeError('actions requires an array');
    return register(sys.vars._actions_or_and, name, regs, cmd, isRaw, orand);
  };
  for (const [suffix, table] of [['alias', '_aliases'], ['action', '_actions'], ['actions', '_actions_or_and']]) {
    sys['un' + suffix] = name => { delete sys.vars[table][name]; };
    for (const [prefix, enabled] of [['enable', true], ['disable', false]]) {
      sys[prefix + suffix] = name => {
        const rule = sys.vars[table][name];
        if (!rule) return false;
        rule.options.enable = enabled;
        return true;
      };
    }
  }
  for (const [suffix, table] of [['Send', '_onsends'], ['Gmcp', '_ongmcps']]) {
    sys['on' + suffix] = (id, fn) => {
      if (!active || faulted) throw abortError();
      if (!id || typeof fn !== 'function') throw new TypeError('Listener requires ID and function');
      validName(id);
      validateCommand(fn);
      reserve(sys.vars[table], id, ['_onsends', '_ongmcps', '_onreceives'], limits.listeners, '监听数量');
      sys.vars[table][id] = fn;
    };
    sys['off' + suffix] = id => { delete sys.vars[table][id]; };
  }
  sys.onReceive = (id, fn, isRaw = false) => {
    if (!active || faulted) throw abortError();
    if (!id || typeof fn !== 'function') throw new TypeError('Listener requires ID and function');
    validName(id);
    validateCommand(fn);
    reserve(sys.vars._onreceives, id, ['_onsends', '_ongmcps', '_onreceives'], limits.listeners, '监听数量');
    sys.vars._onreceives[id] = { func: fn, isRaw: !!isRaw };
  };
  sys.offReceive = id => { delete sys.vars._onreceives[id]; };

  function match(reg, text, global = true) {
    if (typeof reg === 'string') return text.includes(reg) ? [text] : null;
    const clone = new RegExp(reg.source, reg.flags);
    if (!clone.global || !global) return clone.exec(text);
    const matches = [];
    let found;
    while ((found = clone.exec(text)) !== null) {
      matches.push(found);
      if (matches.length > limits.matches) throw resource('正则匹配数量');
      if (!found[0].length) {
        const cp = text.codePointAt(clone.lastIndex);
        clone.lastIndex += clone.unicode && cp > 0xffff ? 2 : 1;
      }
    }
    return matches.length ? matches : null;
  }
  function parseText(text, isRaw) {
    const history = isRaw ? sys.vars.receive_raw_data : sys.vars.receive_clean_data;
    if (!Array.isArray(history)) throw new TypeError('接收历史需要数组');
    history.push(text);
    if (history.length > limits.history) history.splice(0, history.length - limits.history);
    let characters = history.reduce((n, value) => {
      if (typeof value !== 'string') throw new TypeError('接收历史需要文字');
      return n + value.length;
    }, 0);
    while (characters > limits.historyCharacters && history.length) characters -= history.shift().length;
    for (const [name, rule] of Object.entries(sys.vars._actions)) {
      if (!active || faulted || sys.vars._actions[name] !== rule || !rule.options.enable || rule.options.isRaw !== isRaw) continue;
      const args = match(rule.reg, text);
      if (args) run(rule, args, 'action ' + name);
    }
    for (const [name, rule] of Object.entries(sys.vars._actions_or_and)) {
      if (!active || faulted || sys.vars._actions_or_and[name] !== rule || !rule.options.enable || rule.options.isRaw !== isRaw) continue;
      if (rule.options.orand === 'and') {
        for (let i = 0; i <= history.length - rule.reg.length; i++) {
          const args = rule.reg.map((reg, j) => typeof reg === 'string'
            ? (history[i + j].includes(reg) ? history[i + j] : null)
            : match(reg, history[i + j], false));
          if (args.every(arg => arg !== null)) {
            // Consume the first line as the reference API does; overlapping blocks retain their remaining lines.
            history[i] = '';
            run(rule, args, 'actions ' + name);
            break;
          }
        }
      } else {
        for (const reg of rule.reg) {
          if (!active || faulted || !rule.options.enable) break;
          const args = match(reg, text, false);
          if (args) run(rule, args, 'actions ' + name);
        }
      }
    }
  }
  function receive(raw, clean) {
    if (!active || faulted) return false;
    if (typeof raw !== 'string' || typeof clean !== 'string') throw new TypeError('raw and clean text required');
    checkedText(raw, limits.value, '原文记录');
    checkedText(clean, limits.value, '可见记录');
    raw = raw.replace(/\r\n$/, '');
    clean = clean.replace(/\r\n$/, '');
    parseText(raw, true);
    parseText(clean, false);
    for (const [id, listener] of Object.entries(sys.vars._onreceives)) {
      if (sys.vars._onreceives[id] === listener) run(listener.func, listener.isRaw ? raw : clean, 'receive ' + id);
    }
    return true;
  }
  sys._send = command => {
    if (!active || faulted) return false;
    checkedText(command, limits.value, '发送命令');
    effect({ kind: 'send', command });
  };
  sys.send = command => {
    if (!active || faulted) return;
    checkedText(command, limits.value, '命令文字');
    callDepth++;
    try {
      if (callDepth > limits.depth) throw resource('发送回调递归');
      for (const [id, fn] of Object.entries(sys.vars._onsends)) {
        if (sys.vars._onsends[id] === fn) run(fn, command, 'send ' + id);
      }
      return run(command, [], 'command');
    } finally { callDepth--; }
  };
  sys._execCmd = command => run(command);

  function createTimer(callback, milliseconds, repeat, reject) {
    if (!active || faulted) throw abortError();
    if (typeof callback !== 'function') throw new TypeError('Timer requires function');
    if (timers.size >= limits.timers) throw resource('计时数量');
    const ms = Number(milliseconds);
    if (!Number.isFinite(ms) || ms < 0) throw new RangeError('Timer requires nonnegative duration');
    const id = ++serial;
    timers.set(id, { callback, repeat, reject });
    sys._timers.add(id);
    effect({ kind: 'timerStart', id, milliseconds: Math.min(2147483647, Math.max(repeat ? 1 : 0, ms)), repeat });
    return id;
  }
  function clearTimer(id, reason = abortError()) {
    const timer = timers.get(id);
    if (!timer) return false;
    timers.delete(id);
    sys._timers.delete(id);
    effect({ kind: 'timerCancel', id });
    if (timer.reject) timer.reject(reason);
    return true;
  }
  function fireTimer(id) {
    if (!active || faulted) return false;
    const timer = timers.get(id);
    if (!timer) return false;
    if (!timer.repeat) { timers.delete(id); sys._timers.delete(id); }
    run(timer.callback, [], 'timer ' + id);
    return true;
  }
  sys._setTimeout = (fn, ms) => createTimer(fn, ms, false);
  sys._setInterval = (fn, ms) => createTimer(fn, ms, true);
  sys._clearTimer = clearTimer;
  sys.delay = (seconds = 1, cmd) => { validateCommand(cmd); return createTimer(() => run(cmd), Number(seconds) * 1000, false); };
  sys.tick = (seconds = 1, cmd) => { validateCommand(cmd); return createTimer(() => run(cmd), Number(seconds) * 1000, true); };
  sys.tickId = (id, seconds = 1, cmd) => { validateCommand(cmd); clearTimer(id); return sys.tick(seconds, cmd); };
  sys.undelay = clearTimer;
  sys.untick = clearTimer;
  sys.clearTimers = () => {
    for (const id of [...timers.keys()]) {
      try { clearTimer(id); } catch (error) { diagnostic(error, '撤销计时'); }
    }
  };
  sys.sleep = (seconds = 1) => {
    const promise = new Promise((resolve, reject) => createTimer(resolve, Number(seconds) * 1000, false, reject));
    // Cancellation is still observable by await; attach a handler for unawaited sleeps.
    promise.catch(() => {});
    return promise;
  };
  sys.batch = async (commands, seconds = 1) => {
    if (!Array.isArray(commands)) throw new TypeError('batch requires command array');
    if (commands.length > limits.commands) throw resource('批次命令数量');
    for (const command of commands) checkedText(command, limits.value, '批次命令');
    for (const command of commands) {
      if (!active || faulted) throw abortError();
      sys.send(command);
      await sys.sleep(seconds);
    }
  };
  sys.actionOnce = (id, reg, callback, cooldown = 5) => sys.action(id, reg, () => {
    if (Date.now() < (sys.vars._actiononceflags[id] || 0)) return;
    sys.vars._actiononceflags[id] = cooldown > 0 ? Date.now() + cooldown * 1000 : 0;
    return run(typeof callback === 'function' ? () => callback() : callback, [], 'actionOnce ' + id);
  });
  sys.random = () => 'id_' + Date.now() + '_' + (++serial);
  sys.status = () => ({ ...status });
  sys.gps = Object.freeze({
    current: () => gps.roomId ?? null,
    ready: () => gps.ready === true,
    worldKey: () => gps.worldKey ?? null,
    isNavigating: () => gps.navigating === true,
    go(target) {
      const name = checkedText(target, 256, 'GPS 地点').trim();
      if (!name) throw new TypeError('GPS 地点不能为空');
      effect({kind: 'gpsGo', target: name});
    },
    stop: () => effect({kind: 'gpsStop'})
  });
  sys.isbusy = () => status.is_busy === true || status.is_busy === 'true';
  sys.isfighting = () => status.is_fighting === true || status.is_fighting === 'true';
  for (const level of ['note', 'log', 'info', 'warn', 'error']) {
    sys[level] = (value, color) => effect({ kind: 'local', level,
      text: checkedText(String(value), limits.value, '本地提示'), color });
  }
  sys._errorPrint = diagnostic;
  sys.setInput = (value = '') => effect({ kind: 'input', operation: 'set', text: checkedText(String(value), limits.value, '输入文字') });
  sys.appendInput = (value = '') => effect({ kind: 'input', operation: 'append', text: checkedText(String(value), limits.value, '输入文字') });
  sys.timer = (index, label, value, iscountdown, format) => effect({ kind: 'displayTimer', index, label, value, iscountdown, format });

  function parseRegex(value) {
    if (typeof value !== 'string') return value;
    checkedText(value, limits.value, '规则模式');
    const found = /^\/([\s\S]*)\/([dgimsuvy]*)$/.exec(value);
    if (!found) return value;
    return new RegExp(found[1], found[2]);
  }
  function compileCommand(value) {
    if (typeof value !== 'string') throw new TypeError('Definition command requires text');
    checkedText(value, limits.source, '规则源码');
    const source = value.trim();
    const command = /^(?:async\s+)?function\b/.test(source) ? (0, eval)('(' + source + '\n)') : value;
    validateCommand(command);
    return command;
  }
  function parseValue(value) {
    if (typeof value !== 'string') return value;
    checkedText(value, limits.value, '变量文字');
    const text = value.trim();
    if (text === 'undefined') return undefined;
    if (['null', 'true', 'false'].includes(text)) return JSON.parse(text);
    if (/^-?\d+(?:\.\d+)?$/.test(text)) return Number(text);
    if ((text.startsWith('{') && text.endsWith('}')) || (text.startsWith('[') && text.endsWith(']'))) {
      try { return JSON.parse(text); } catch (_) { return text; }
    }
    return text;
  }
  function functionPath(namespace, name, value) {
    validName(name);
    const parts = name.split('.');
    if (parts.some(p => !/^[A-Za-z_$][\w$]*$/.test(p) || ['__proto__', 'constructor', 'prototype'].includes(p))) {
      throw new TypeError('Unsafe function name');
    }
    for (const part of parts.slice(0, -1)) {
      if (!Object.prototype.hasOwnProperty.call(namespace, part)) namespace[part] = dictionary();
      namespace = namespace[part];
      if (!namespace || !['object', 'function'].includes(typeof namespace)) throw new TypeError('Function namespace collision');
    }
    namespace[parts[parts.length - 1]] = value;
  }
  function loadDefinitions(data, prefix = 'com.') {
    if (!active || faulted) throw abortError();
    if (!['com', 'com.', 'my', 'my.'].includes(prefix)) throw new TypeError('Namespace must be com or my');
    if (!data || typeof data !== 'object' || Array.isArray(data)) throw new TypeError('Definition object required');
    const ns = prefix.startsWith('my') ? my : com;
    const key = prefix.startsWith('my') ? 'my' : 'com';
    data = JSON.parse(serialized(data, limits.definitions, '定义归档'));
    if (Object.keys(data).length > limits.rules) throw resource('定义数量');
    // Commit the archive only after all enabled definitions compile successfully.
    const unknown = [];
    const plans = Object.entries(data).map(([id, definition]) => {
      validName(id);
      if (!definition || typeof definition !== 'object') throw new TypeError('Invalid definition ' + id);
      const d = { ...definition };
      const plan = { id, d };
      if (!['fun', 'var', 'alias', 'action', 'actions_or', 'actions_and'].includes(d.type)) {
        plan.unsupported = true;
        unknown.push(id);
        if (d.enable) diagnostic(new Error('定义类型尚未支持：' + String(d.type)), '定义 ' + id);
        return plan;
      }
      if (!d.enable) return plan;
      if (d.type === 'var') {
        validName(d.name);
        serialized(d.data, limits.structure, '变量数据');
        plan.value = parseValue(d.data);
      } else if (d.type === 'fun') {
        validName(d.name);
        checkedText(d.data, limits.source, '函数源码');
        plan.value = (0, eval)('(' + d.data + '\n)');
        if (typeof plan.value !== 'function') throw new TypeError('Function definition requires function');
        functionPath(dictionary(), d.name, plan.value);
      } else {
        plan.name = typeof d.name === 'string' && d.name.trim() ? d.name : 'import_' + key + '_' + id;
        validName(plan.name);
        plan.cmd = compileCommand(d.cmd);
        if (d.type === 'action') plan.reg = parseRegex(d.reg);
        if (d.type.startsWith('actions_')) {
          if (!Array.isArray(d.reg) || !d.reg.length) throw new TypeError('Multi-action requires patterns');
          if (d.reg.length > limits.history) throw resource('规则模式数量');
          plan.reg = d.reg.map(parseRegex);
        }
        if (d.type !== 'alias') {
          const regs = Array.isArray(plan.reg) ? plan.reg : [plan.reg];
          if (regs.some(r => typeof r !== 'string' && !(r instanceof RegExp))) throw new TypeError('Invalid pattern');
        }
      }
      return plan;
    });
    for (const plan of plans) {
      const d = plan.d;
      if (!d.enable || plan.unsupported) continue;
      if (d.type === 'var') ns.vars[d.name] = plan.value;
      else if (d.type === 'fun') functionPath(ns, d.name, plan.value);
      else if (d.type === 'alias') sys.alias(plan.name, plan.cmd);
      else if (d.type === 'action') sys.action(plan.name, plan.reg, plan.cmd, d.isRaw);
      else sys.actions(plan.name, plan.reg, plan.cmd, d.isRaw, d.type === 'actions_and' ? 'and' : 'or');
    }
    definitions[key] = data;
    unsupportedDefinitions[key] = unknown;
    return plans.length;
  }
  sys._loadJson = (data, prefix) => entry('导入定义', () => loadDefinitions(data, prefix));

  function loadModules(files) {
    const cache = new Map();
    const loading = new Set();
    function resolve(parent, request) {
      checkedText(request, limits.name, '模块路径');
      if (!request.startsWith('./') && !request.startsWith('../')) {
        throw new Error('请使用包内相对路径：' + request);
      }
      const path = parent.split('/').slice(0, -1);
      for (const part of request.split('/')) {
        if (part === '.') continue;
        if (part === '..') {
          if (!path.length) throw new Error('模块超出脚本包：' + request);
          path.pop();
        } else path.push(part);
      }
      const key = path.join('/');
      return key.endsWith('.js') ? key : key + '.js';
    }
    function requireFrom(parent) {
      return request => {
        const key = resolve(parent, request);
        if (cache.has(key)) return cache.get(key);
        if (!Object.prototype.hasOwnProperty.call(files, key)) throw new Error('缺少模块：' + key);
        if (loading.has(key)) throw new Error('循环依赖：' + [...loading, key].join(' → '));
        loading.add(key);
        try {
          const module = { exports: {} };
          const execute = new Function('require', 'module', 'exports', checkedText(files[key], limits.source, key));
          execute(requireFrom(key), module, module.exports);
          cache.set(key, module.exports);
          return module.exports;
        } finally { loading.delete(key); }
      };
    }
    root.require = requireFrom('main.js');
  }

  root.__sysHost = Object.freeze({
    loadModules,
    receive: (raw, clean) => entry('接收记录', () => receive(raw, clean)),
    command: command => entry('执行命令', () => sys.send(command)),
    fireTimer: id => entry('计时回调', () => fireTimer(id)),
    loadDefinitions: (data, prefix) => entry('导入定义', () => loadDefinitions(data, prefix)),
    execute: (source, invoke = true) => entry('执行源码', () => {
      checkedText(source, limits.source, '脚本源码');
      const value = (0, eval)(invoke ? '(' + source + '\n)' : source);
      return invoke ? run(value, [], 'script') : value;
    }),
    gmcp: data => entry('结构消息', () => {
      serialized(data, limits.structure, '结构消息');
      for (const [id, fn] of Object.entries(sys.vars._ongmcps)) {
        if (sys.vars._ongmcps[id] === fn) run(fn, data, 'gmcp ' + id);
      }
      return true;
    }),
    updateGps: value => { gps = value; },
    updateStatus: value => entry('角色快照', () => {
      if (!value || typeof value !== 'object' || Array.isArray(value)) throw new TypeError('Status object required');
      const next = { ...status, ...value };
      serialized(next, limits.structure, '角色快照');
      status = next;
      if (value.id !== undefined) sys.id = String(value.id);
      if (value.name !== undefined) sys.name = String(value.name);
    }),
    restoreVariables: value => entry('恢复脚本变量', () => {
      if (!value || typeof value !== 'object' || Array.isArray(value)) throw new TypeError('Variable state object required');
      for (const [key, target] of [['com', com], ['my', my]]) {
        const source = value[key];
        if (source === undefined) continue;
        if (!source || typeof source !== 'object' || Array.isArray(source)) throw new TypeError('Variable namespace required');
        for (const [name, item] of Object.entries(source)) {
          validName(name);
          serialized(item, limits.structure, '变量数据');
          target.vars[name] = JSON.parse(JSON.stringify(item));
        }
      }
    }),
    exportDefinitions: (namespace = 'com') => {
      if (!['com', 'my'].includes(namespace)) throw new TypeError('Namespace must be com or my');
      return JSON.parse(JSON.stringify(definitions[namespace] || {}));
    },
    snapshot: () => ({ active, faulted, limits, timers: [...timers.keys()], pending: pending.size,
      aliases: Object.keys(sys.vars._aliases), actions: Object.keys(sys.vars._actions),
      multiActions: Object.keys(sys.vars._actions_or_and),
      unsupportedDefinitions: JSON.parse(JSON.stringify(unsupportedDefinitions)),
      variables: { com: JSON.parse(JSON.stringify(com.vars)), my: JSON.parse(JSON.stringify(my.vars)) },
      history: { raw: sys.vars.receive_raw_data.length, clean: sys.vars.receive_clean_data.length } }),
    stop: () => entry('停止脚本', () => {
      try { sys.clearTimers(); }
      finally {
        active = false;
        for (const key of ['_aliases', '_actions', '_actions_or_and', '_onsends', '_onreceives', '_ongmcps']) sys.vars[key] = dictionary();
        sys.vars.receive_raw_data.length = sys.vars.receive_clean_data.length = 0;
      }
    }, true)
  });
})(globalThis);

''';
