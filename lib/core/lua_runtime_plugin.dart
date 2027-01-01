// [INPUT]: Lua 5.1 兼容环境、模块私有宿主函数与会话快照。
// [OUTPUT]: 收发钩子、按优先级调度的触发器和别名、可取消回调和会话查询接口。
// [POS]: Lua 工作进程的插件引导层，闭包留在 VM，宿主按名称调度计时器。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'lua_runtime.dart';

void _pushSessionValue(LuaState lua, Object? value, [int depth = 0]) {
  if (depth > 24 || !lua.checkStack(3)) {
    throw const FormatException('Lua会话快照嵌套过深');
  }
  switch (value) {
    case null:
      lua.pushNil();
    case bool flag:
      lua.pushBoolean(flag);
    case int number:
      lua.pushInteger(number);
    case double number:
      lua.pushNumber(number);
    case String text:
      lua.pushString(text);
    case List<Object?> items:
      lua.createTable(items.length, 0);
      for (var index = 0; index < items.length; index++) {
        _pushSessionValue(lua, items[index], depth + 1);
        lua.rawSetI(-2, index + 1);
      }
    case Map<Object?, Object?> fields:
      lua.createTable(0, fields.length);
      for (final entry in fields.entries) {
        final key = entry.key;
        if (key is! String) throw const FormatException('会话字段名须为字符串');
        lua.pushString(key);
        _pushSessionValue(lua, entry.value, depth + 1);
        lua.rawSet(-3);
      }
    default:
      throw const FormatException('Lua会话快照只接受基础值、列表和字符串键表');
  }
}

const _luaPluginApi = r'''
local entry = __jiumeng_module
local readSection, cancelAll = __jiumeng_session, __jiumeng_cancel_all
local addTimer, delTimer = AddTimer, DelTimer
local run, getVar, setVar = Run, GetVar, SetVar
local triggers, aliases, timers = {}, {}, {}
local sequence = 0

Echo = Note
function Get(name, fallback)
  local value = getVar(name)
  if value == nil then return fallback end
  return value
end
function Set(name, value)
  if value == nil then return Delete(name) end
  setVar(name, tostring(value))
end

-- 脚本可长期持有代理。工作进程在每次调用前刷新快照缓存。
local function view(section, methods, navigate)
  local function snapshot()
    local cache = __jiumeng_snapshot
    if not cache[section] then cache[section] = readSection(section) or {} end
    return cache[section]
  end
  return setmetatable(methods or {}, {
    __index = function(_, key) return snapshot()[key] end,
    __call = function(_, key, fallback)
      if key == nil then return snapshot() end
      if navigate then return navigate(key) end
      local value = snapshot()[key]
      if value == nil then return fallback end
      return value
    end,
    __pairs = function() return pairs(snapshot()) end,
    __len = function() return #snapshot() end,
  })
end
Room = view('room')
Person = view('person')
Attributes = view('attributes')
Inventory = view('inventory')
Session = view('session')
GPS = view('gps', {
  Go = GpsGo, Stop = GpsStop,
  GetRoomData = GpsGetRoomData, SetRoomData = GpsSetRoomData,
  Get = GpsGetRoomData, Set = GpsSetRoomData,
  Current = function() return GPS.roomId or Room.id end,
  IsNavigating = function() return GPS.navigating == true end,
}, GpsGo)

local function nextId()
  sequence = sequence + 1
  return tostring(sequence)
end
local function checkName(name)
  assert(type(name) == 'string' and name ~= '' and not name:find('%c'), '注册名称无效')
  assert((utf8.len(name) or #name) <= 80, '注册名称超过上限')
  return name
end
local function action(callback)
  if type(callback) == 'function' then return callback end
  assert(type(callback) == 'string' and callback ~= '', '需要回调函数或指令')
  return function() run(callback) end
end

-- 只在编辑时复制列表。回调可取消或替换本轮尚未匹配的规则。
local function removeRule(rules, name)
  local updated = {}
  for _, rule in ipairs(rules) do
    if rule.name == name then
      rule.active = false
    else
      updated[#updated + 1] = rule
    end
  end
  return updated
end
local function register(rules, name, pattern, callback, priority)
  if callback == nil then
    name, pattern, callback = '__rule_' .. nextId(), name, pattern
  end
  checkName(name)
  assert(type(pattern) == 'string' and pattern ~= '', '需要 Lua 匹配模式')
  if priority == nil then priority = 0 end
  assert(type(priority) == 'number' and math.tointeger(priority), '优先级须为整数')
  local rule = {name = name, pattern = pattern, callback = action(callback), active = true, priority = priority}
  local updated = removeRule(rules, name)
  local index = #updated + 1
  while index > 1 and updated[index - 1].priority < priority do
    index = index - 1
  end
  table.insert(updated, index, rule)
  return updated, name
end
function Trigger(name, pattern, callback, priority)
  local id
  triggers, id = register(triggers, name, pattern, callback, priority)
  return id
end
function Alias(name, pattern, callback, priority)
  local id
  aliases, id = register(aliases, name, pattern, callback, priority)
  return id
end
local function fire(rule, line, raw, first, last, ...)
  if not first then return false end
  local captures = {[0] = line:sub(first, last), ...}
  local result = rule.callback(line, captures, raw)
  return result ~= 1 and result ~= '1'
end
local function match(rules, line, raw, sending)
  for _, rule in ipairs(rules) do
    if rule.active then
      local intercepted = fire(rule, line, raw, line:find(rule.pattern))
      if sending and intercepted then return 0 end
    end
  end
end
local function hook(name)
  local fn = _G[name]
  if type(fn) == 'function' then return fn end
  local module = package.loaded[entry]
  if type(module) == 'table' then fn = module[name] end
  if type(fn) == 'function' then return fn end
end
function __jiumeng_receive(line, raw)
  local receive = hook('OnReceive') or hook('on_frame')
  local result
  if receive then result = receive(line, raw) end
  if #triggers > 0 and line and (line ~= '' or raw ~= '') then
    match(triggers, line, raw, false)
  end
  return result
end
function __jiumeng_send(command)
  local send = hook('OnSend')
  local result
  if send then
    result = send(command)
    if result == 0 or result == '0' or result == false then return result end
  else
    local handle = hook('on_command')
    if handle and handle(command) == true then return 0 end
  end
  if #aliases > 0 and command and match(aliases, command, command, true) == 0 then
    return 0
  end
  return result
end

-- 回调携带注册序号。同名替换后，排队中的旧回调直接退出。
function Timer(name, delay, callback, count)
  local id = nextId()
  if type(name) == 'number' then
    name, delay, callback, count = '__timer_' .. id, name, delay, callback
  end
  if type(delay) == 'function' then delay, callback = callback, delay end
  if type(callback) == 'number' then callback, count = count, callback end
  checkName(name)
  count = count or 0
  assert(math.tointeger(delay) and math.tointeger(count), '计时器需要整数毫秒和次数')
  local timer = {id = id, callback = action(callback), remaining = tonumber(count)}
  addTimer(name, '__jiumeng_tick:' .. id, delay, count)
  timers[name] = timer
  return name
end
function DoAfter(name, delay, callback)
  if type(name) == 'number' then return Timer(name, delay, 1) end
  return Timer(name, delay, callback, 1)
end
function __jiumeng_tick(name, id)
  local timer = timers[name]
  if not timer or timer.id ~= id then return end
  if timer.remaining > 0 then
    timer.remaining = timer.remaining - 1
    if timer.remaining == 0 then timers[name] = nil end
  end
  timer.callback(name)
end
function AddTimer(name, command, delay, count)
  addTimer(name, command, delay, count)
  timers[name] = nil
end
function DelTimer(name)
  delTimer(name)
  timers[name] = nil
end
function Stop(name)
  if name == nil then
    for _, rule in ipairs(triggers) do rule.active = false end
    for _, rule in ipairs(aliases) do rule.active = false end
    triggers, aliases, timers = {}, {}, {}
    cancelAll()
    return
  end
  checkName(name)
  triggers = removeRule(triggers, name)
  aliases = removeRule(aliases, name)
  DelTimer(name)
end
mud_log, mud_get, mud_send = Echo, Get, Send
mud_timer, mud_timer_cancel = DoAfter, DelTimer
''';
