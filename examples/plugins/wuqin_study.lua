-- [INPUT]: 接收新版 on_frame 文本帧，读取插件 cfg，调用 mud_send、mud_timer 和 mud_log。
-- [OUTPUT]: 提供 wuqin start/stop/status，被动连续演练五禽戏并在边界条件下暂停。
-- [POS]: fy26-junmxiao 的知识技能挂机入口；不修改客户端源码，不依赖角色名或固定等级。
-- [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

-- 风云2026 五禽戏挂机 · Jiumeng V2 Lua 插件
--
-- Commands:
--   wuqin start   读取一次技能状态后开始演练
--   wuqin stop    停止并保留本次计数
--   wuqin status  显示版本、阶段、次数和等级
--
-- Optional variables set by the host:
--   wuqin_target       target level, default 258
--   wuqin_command      exercise command, default "play wuqin"
--   wuqin_retry_ms     busy retry delay, default 7000
--   wuqin_auto_sleep   1/true: send sleep on low spirit, default false

local VERSION = "2026.12.30.3"

local CFG = {
  SKILL = "wuqin",
  STATUS = "skills -wuqin",
  EXERCISE = "play wuqin",
  RETRY_TIMER = "wuqin_study_retry",
  RETRY_MS = 7000,
  DEFAULT_TARGET = nil,
}

local S = {
  active = false,
  state = "idle",
  level = nil,
  target = CFG.DEFAULT_TARGET,
  rounds = 0,
  gains = 0,
  last_gain = 0,
  last_message = "",
  started_at = "",
}

local function trim(value)
  if type(value) ~= "string" then return "" end
  return value:gsub("^%s+", ""):gsub("%s+$", "")
end

local function clean(value)
  if type(value) ~= "string" then return "" end
  local escape = string.char(27)
  local bell = string.char(7)
  value = value:gsub("\r", "")
  value = value:gsub(escape .. "%[[0-9;?]*[ -/]*[@-~]", "")
  return value:gsub(escape .. "%][^" .. bell .. "]*" .. bell, "")
end

local function note(message)
  mud_log("[五禽戏] " .. tostring(message))
end

local announced = false
local function announce()
  if announced then return end
  announced = true
  note("脚本版本 " .. VERSION .. " 已加载")
end
announce()

local function send(command)
  if type(command) == "string" and trim(command) ~= "" then
    mud_send(trim(command))
  end
end

local timers = {}

local function timer_off(name)
  local timer = timers[name]
  if timer then
    mud_timer_cancel(timer)
    timers[name] = nil
  end
end

local function timer_on(name, fn, delay)
  timer_off(name)
  timers[name] = mud_timer(delay, function()
    timers[name] = nil
    local callback = _G[fn]
    if type(callback) == "function" then callback() end
  end)
  return true
end

local function get_var(name)
  local value = mud_get(name)
  return type(value) == "string" and trim(value) or ""
end

local function bool_var(name)
  local value = get_var(name):lower()
  return value == "1" or value == "true" or value == "yes" or value == "on"
end

local function target_from_config()
  local value = tonumber(get_var("wuqin_target"))
  if value and value >= 1 then return math.floor(value) end
  return CFG.DEFAULT_TARGET
end

local function command_from_config()
  local value = get_var("wuqin_command")
  if value ~= "" then return value end
  return CFG.EXERCISE
end

local function retry_ms()
  local value = tonumber(get_var("wuqin_retry_ms"))
  if value and value >= 1000 then return math.floor(value) end
  return CFG.RETRY_MS
end

local function parse_level(text)
  local level = text:match("已达到%s*(%d+)%s*级")
  if level then return tonumber(level) end
  level = text:match("五禽戏[^\n]*%s(%d+)%s*/")
  if level then return tonumber(level) end
  level = text:match("wuqin[^\n]*%s(%d+)%s*/")
  if level then return tonumber(level) end
  return nil
end

local function stop_internal(reason)
  timer_off(CFG.RETRY_TIMER)
  S.active = false
  S.state = "idle"
  S.last_message = reason or "手动停止"
  note("停止：" .. S.last_message ..
    "；演练=" .. tostring(S.rounds) ..
    "，进步=" .. tostring(S.gains) ..
    "，等级=" .. tostring(S.level or "未知") .. "/" .. tostring(S.target))
end

local function pause_for_condition(reason, auto_sleep)
  timer_off(CFG.RETRY_TIMER)
  S.state = "paused"
  S.last_message = reason
  note("暂停：" .. reason)
  if auto_sleep and bool_var("wuqin_auto_sleep") then send("sleep") end
end

local function request_status()
  S.state = "reading_status"
  send(CFG.STATUS)
end

local function request_limit()
  S.state = "reading_limit"
  send("research wuqin with limit")
end

local function exercise_next()
  if not S.active then return end
  if S.level and S.level >= S.target then
    stop_internal("已达到目标等级")
    return
  end
  S.state = "exercising"
  send(command_from_config())
end

function wuqin_study_retry()
  if not S.active then return end
  exercise_next()
end

local function start()
  if S.active then note("已经在运行；请先输入 wuqin stop") return end
  S.active = true
  S.state = "reading_limit"
  S.level = nil
  S.target = target_from_config()
  S.rounds, S.gains, S.last_gain = 0, 0, 0
  S.last_message = ""
  S.started_at = os.date("%Y-%m-%d %H:%M:%S")
  note("开始；先读取 wuqin 研究上限")
  if S.target then request_status() else request_limit() end
end

local function status()
  note("version=" .. VERSION ..
    " active=" .. tostring(S.active) ..
    " state=" .. tostring(S.state) ..
    " level=" .. tostring(S.level or "未知") .. "/" .. tostring(S.target) ..
    " rounds=" .. tostring(S.rounds) ..
    " gains=" .. tostring(S.gains) ..
    " last_gain=" .. tostring(S.last_gain) ..
    " last=" .. tostring(S.last_message or "-"))
end

local function blocked_condition(text)
  if text:find("心神不足", 1, true) or text:find("心神已经耗尽", 1, true) then
    return "心神不足"
  end
  if text:find("饥饿", 1, true) or text:find("肚子饿", 1, true) or text:find("食物不足", 1, true) then
    return "食物不足"
  end
  if text:find("口渴", 1, true) or text:find("饮水不足", 1, true) then
    return "饮水不足"
  end
  if text:find("动作过大", 1, true) or text:find("闪了腰", 1, true) or text:find("失去行动能力", 1, true) then
    return "身体状态未恢复"
  end
  return nil
end

local function handle_send(command)
  local text = trim(clean(command))
  local lc = text:lower()
  if lc == "wuqin start" then start(); return 0 end
  if lc == "wuqin stop" then stop_internal("手动停止"); return 0 end
  if lc == "wuqin status" then status(); return 0 end
  return 1
end

local function handle_receive(first, second)
  local visible = clean(first)
  local raw = clean(second)
  if raw ~= "" and visible ~= "" and raw ~= visible then
    visible = visible .. "\n" .. raw
  elseif visible == "" then
    visible = raw
  end
  if visible == "" or not S.active then return 1 end

  local condition = blocked_condition(visible)
  if condition then
    pause_for_condition(condition, true)
    return 1
  end

  if S.state == "reading_limit" then
    local cap = visible:match("最高等级为%s*(%d+)")
    if cap then
      S.target = tonumber(cap)
      note("检测到研究上限：" .. tostring(S.target))
      request_status()
    elseif visible:find("没有这项技能", 1, true) then
      stop_internal("当前账号没有 wuqin 技能")
    end
    return 1
  end

  if visible:find("进入梦乡", 1, true) or visible:find("睡着了", 1, true) then
    timer_off(CFG.RETRY_TIMER)
    S.state = "paused"
    S.last_message = "进入梦乡，等待醒来回执"
    note(S.last_message)
    return 1
  end

  local level = parse_level(visible)
  if level then S.level = level end

  if S.state == "reading_status" and (visible:find("五禽戏", 1, true) or visible:find("wuqin", 1, true)) then
    if S.level and S.level >= S.target then
      stop_internal("已达到目标等级")
    else
      exercise_next()
    end
    return 1
  end

  if S.state == "exercising" then
    if visible:find("开始演练", 1, true) then
      S.rounds = S.rounds + 1
    end
    if visible:find("进步了", 1, true) then
      S.gains = S.gains + 1
      S.last_gain = S.level or 0
    end
    if visible:find("演练完毕", 1, true) then
      if S.level and S.level >= S.target then
        stop_internal("已达到目标等级")
      else
        exercise_next()
      end
      return 1
    end
    if visible:find("你现在正忙", 1, true) or visible:find("忙得很", 1, true) then
      S.state = "retry_wait"
      timer_on(CFG.RETRY_TIMER, "wuqin_study_retry", retry_ms())
      return 1
    end
  elseif S.state == "paused" then
    if visible:find("翻了个身", 1, true) or visible:find("醒了", 1, true) or
       visible:find("醒来了", 1, true) then
      note("检测到恢复提示；重新读取 wuqin 状态")
      request_status()
    end
  end
  return 1
end

function on_frame(text)
  handle_receive(text, "")
end

function on_command(command)
  return handle_send(command) == 0
end

return true
