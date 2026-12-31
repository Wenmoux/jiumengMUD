// [INPUT]: Lua 5.5基础库与宿主临时开放的调试函数。
// [OUTPUT]: Lua 5.1常用别名、函数环境和内存模块加载兼容。
// [POS]: 原Lua源码载入前的引导层，调试库在引导结束前隐藏。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

const lua51Compatibility = r'''
local globals = _G
local safeLoad = load
local hostFunctions = setmetatable({}, {__mode = "k"})
local getinfo = debug.getinfo
local getupvalue = debug.getupvalue
local upvaluejoin = debug.upvaluejoin
debug = nil

unpack = table.unpack
loadstring = function(source, name)
  return safeLoad(source, name, "t", globals)
end
table.getn = function(value) return #value end
table.maxn = function(value)
  local maximum = 0
  for key in pairs(value) do
    if type(key) == "number" and key > maximum then maximum = key end
  end
  return maximum
end
math.mod = math.fmod
string.gfind = string.gmatch

local environments = setmetatable({}, {__mode = "k"})
local function environmentIndex(fn)
  for index = 1, math.huge do
    local name = getupvalue(fn, index)
    if name == nil then return nil end
    if name == "_ENV" then return index end
  end
end
local function setEnvironment(fn, environment)
  local index = environmentIndex(fn)
  if index ~= nil then
    local function holder() return environment end
    upvaluejoin(fn, index, holder, 1)
  end
  environments[fn] = environment
  return fn
end
local function resolveFunction(target, default)
  if target == nil then target = default end
  if type(target) == "function" then return target end
  if type(target) ~= "number" or target < 0 or target % 1 ~= 0 then
    error("函数环境需要函数或非负整数层级", 3)
  end
  if target == 0 then
    error("线程级函数环境尚未支持", 3)
  end
  local info = getinfo(target + 2, "f")
  if info == nil then error("函数环境层级超出范围", 3) end
  return info.func
end
getfenv = function(target)
  if target == 0 then return globals end
  local fn = resolveFunction(target, 1)
  local tracked = environments[fn]
  if tracked ~= nil then return tracked end
  local index = environmentIndex(fn)
  if index == nil then return globals end
  local _, environment = getupvalue(fn, index)
  return environment
end
setfenv = function(target, environment)
  if type(environment) ~= "table" then
    error("函数环境需要表", 2)
  end
  local fn = resolveFunction(target, 1)
  local info = getinfo(fn, "S")
  if info.what == "C" or hostFunctions[fn] then error("不能修改宿主函数环境", 2) end
  return setEnvironment(fn, environment)
end

local loaded = {}
local preload = {}
local loading = {}
package = {loaded = loaded, preload = preload, loading = loading}
for _, name in ipairs({"_G", "coroutine", "string", "table", "math", "utf8", "os"}) do
  if globals[name] ~= nil then loaded[name] = globals[name] end
end
package.seeall = function(value)
  local meta = getmetatable(value) or {}
  meta.__index = globals
  setmetatable(value, meta)
end
require = function(name)
  if type(name) ~= "string" then error("模块名称需要文字", 2) end
  if loaded[name] == loading then error("模块循环加载或此前加载失败：" .. name, 2) end
  if loaded[name] then return loaded[name] end
  local loader = preload[name]
  if type(loader) ~= "function" then
    error("模块没有包内预载函数：" .. name, 2)
  end
  loaded[name] = loading
  local result = loader(name)
  if result ~= nil then loaded[name] = result end
  if loaded[name] == loading then loaded[name] = true end
  return loaded[name]
end
module = function(name, ...)
  if type(name) ~= "string" or name == "" then
    error("模块名称需要非空文字", 2)
  end
  local value = loaded[name]
  if value == nil or value == true or value == loading then
    local parent = globals
    local components = {}
    for component in name:gmatch("[^.]+") do
      components[#components + 1] = component
    end
    for index, component in ipairs(components) do
      local current = rawget(parent, component)
      if current == nil then current = {}; rawset(parent, component, current) end
      if type(current) ~= "table" then
        error("模块路径与现有值冲突：" .. name, 2)
      end
      parent = current
      if index == #components then value = current end
    end
    loaded[name] = value
  end
  if type(value) ~= "table" then error("模块已载入为非表值：" .. name, 2) end
  if value._NAME == nil then
    value._M = value
    value._NAME = name
    value._PACKAGE = name:match("^(.*%.)") or ""
  end
  local caller = getinfo(2, "f")
  if caller == nil then error("模块调用缺少Lua调用环境", 2) end
  setEnvironment(caller.func, value)
  for index = 1, select("#", ...) do
    local option = select(index, ...)
    if type(option) ~= "function" then error("模块选项需要函数", 2) end
    option(value)
  end
end
for _, fn in ipairs({loadstring, getfenv, setfenv, module, require,
  table.getn, table.maxn, package.seeall}) do hostFunctions[fn] = true end
''';
