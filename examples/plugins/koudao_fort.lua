-- [INPUT]: 接收新版 on_frame 文本帧，读取插件 cfg，调用 mud_send、mud_timer 和 mud_log。
-- [OUTPUT]: 提供 koudao start/stop/status，完成工事接差、动态击杀、斥候返程和结算。
-- [POS]: fy26-junmxiao 的寇岛工事 Lua 入口；不修改客户端源码。
-- [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
-- 风云2026 寇岛西北工事 · Jiumeng V2 Lua 插件
--
-- Commands:
--   koudao start   start one loop from 寇岛入口
--   koudao stop    stop and keep current counters
--   koudao status  show rounds, kills and potential
--
-- This module uses on_frame for every server message. It never polls hp or look;
-- id here is sent only after the server announces a monster.

local VERSION = "2026.12.29.8"

local CFG = {
  ASK = "ask nanwang shizi about 西北工事",
  REPORT = "ask nanwang shizi about report",
  PFM = "perform auto",
  FIGHT_GAP_MS = 3000,
  FIGHT_TIMER = "koudao_fort_fight",
  NEXT_TIMER = "koudao_fort_next",
  ROUND_GUARD_TIMER = "koudao_fort_round_guard",
  ROUND_GUARD_MS = 330000, -- 5分30秒；漏回执时强制 out 并回入口交差
  NEXT_GAP_MS = 700,
  MAX_KILLS_PER_ROUND = 3, -- 每趟上限；也可设置变量 koudao_kill_limit 覆盖
  KILL_LIMIT_VAR = "koudao_kill_limit",
}

local S = {
  active = false,
  state = "idle",
  move_step = 0,
  return_step = 0,
  room = "unknown",
  target = nil,
  last_spawn = "",
  id_collect = false,
  fight_timer = false,
  combat_command = "perform auto",
  kills_round = 0,
  kill_limit = 3,
  stats = { rounds = 0, kills = 0, potential = 0, last_potential = 0 },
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
  mud_log("[寇岛工事] " .. tostring(message))
end

local version_announced = false
local version_announced = false
local function announce_version()
  if version_announced then return end
  version_announced = true
  note("脚本版本 " .. VERSION .. " 已加载")
end

announce_version()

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

local function timer_on(name, fn, delay, repetitions)
  timer_off(name)
  local remaining = repetitions or 1
  local function fire()
    local callback = _G[fn]
    if type(callback) == "function" then callback() end
    remaining = remaining - 1
    if remaining > 0 then
      timers[name] = mud_timer(delay, fire)
    else
      timers[name] = nil
    end
  end
  timers[name] = mud_timer(delay, fire)
  return true
end

local function contains(text, phrase)
  return text ~= "" and phrase ~= "" and text:find(phrase, 1, true) ~= nil
end

local function any(text, phrases)
  for i = 1, #phrases do
    if contains(text, phrases[i]) then return true end
  end
  return false
end

local function get_var(name)
  local value = mud_get(name)
  return type(value) == "string" and trim(value) or ""
end

local function configured_kill_limit()
  local value = tonumber(get_var(CFG.KILL_LIMIT_VAR))
  if value and value >= 1 then return math.floor(value) end
  return CFG.MAX_KILLS_PER_ROUND
end

local function kill_limit_reached()
  return S.kills_round >= S.kill_limit
end

-- 这些阶段函数在 stop_fight_timer 定义前就会调用它，必须前置声明。
local stop_fight_timer

local function wait_for_scout_after_limit()
  stop_fight_timer()
  S.target = nil
  S.id_collect = false
  S.state = "waiting_scout"
  note("本趟已击杀 " .. tostring(S.kills_round) .. " 只，等待斥候")
end

local function self_id(id, name)
  local ids = {
    get_var("player"), get_var("name"), get_var("id"),
    get_var("character"), get_var("role"), get_var("player_id"),
  }
  for i = 1, #ids do
    if ids[i] ~= "" and (ids[i] == id or ids[i] == name) then return true end
  end
  return false
end

local function arm_fight_timer()
  timer_off(CFG.FIGHT_TIMER)
  S.fight_timer = true
  timer_on(CFG.FIGHT_TIMER, "koudao_fort_fight_tick", CFG.FIGHT_GAP_MS, 1)
end

stop_fight_timer = function()
  S.fight_timer = false
  timer_off(CFG.FIGHT_TIMER)
end

local function stop_round_guard()
  timer_off(CFG.ROUND_GUARD_TIMER)
end

local function start_return(reason, context)
  stop_fight_timer()
  stop_round_guard()
  S.state = "returning"
  S.target = nil
  S.id_collect = false
  if reason then note(reason) end

  -- 斥候可能在核心或外层工事出现。核心只有 out，外层直接 south；
  -- return_step 必须与首个出口命令一致，避免多发 out 后卡在外层。
  local at_core = contains(context or "", "工事核心") or S.room == "core"
  local at_outer = not at_core and
    (contains(context or "", "西北工事") or S.room == "outer")
  if at_outer then
    S.return_step = 2
    S.room = "outer"
    send("south")
  else
    S.return_step = 1
    send("out")
  end
end

function koudao_fort_round_guard()
  if not S.active then return end
  if S.state == "idle" or S.state == "reporting" or S.state == "next_wait" or
      S.state == "report_wait" or S.state == "retry_wait" then
    return
  end
  start_return("超过 5 分 30 秒未收到结算，执行兜底 out 并回入口")
end

local function arm_round_guard()
  stop_round_guard()
  timer_on(CFG.ROUND_GUARD_TIMER, "koudao_fort_round_guard", CFG.ROUND_GUARD_MS, 1)
end

function koudao_fort_fight_tick()
  if not S.active or not S.fight_timer or S.state ~= "fighting" then
    stop_fight_timer()
    return
  end
  send(S.combat_command ~= "" and S.combat_command or CFG.PFM)
  timer_on(CFG.FIGHT_TIMER, "koudao_fort_fight_tick", CFG.FIGHT_GAP_MS, 1)
end

local function reset_round_state()
  stop_round_guard()
  S.move_step = 0
  S.return_step = 0
  S.room = "unknown"
  S.target = nil
  S.last_spawn = ""
  S.id_collect = false
  S.kills_round = 0
  S.kill_limit = configured_kill_limit()
  S.state = "resting"
end

local function stop_internal(reason)
  stop_fight_timer()
  stop_round_guard()
  timer_off(CFG.NEXT_TIMER)
  S.active = false
  S.state = "idle"
  S.target = nil
  S.id_collect = false
  note("停止：" .. tostring(reason or "手动停止") ..
    "；趟数=" .. tostring(S.stats.rounds) ..
    "，击杀=" .. tostring(S.stats.kills) ..
    "，潜能=" .. tostring(S.stats.potential))
end

local function start_route()
  S.state = "moving"
  S.move_step = 1
  send("east")
end

local function start_next_round()
  if not S.active then return end
  reset_round_state()
  send("rest")
end

local function accepted_fort(text)
  return (contains(text, "西北工事近来") and contains(text, "协助镇守")) or
    (contains(text, "你且去协助") and contains(text, "镇守"))
end

local function is_scout(text)
  if contains(text, "斥候登上工事") and contains(text, "倭寇已被击退") then
    return true
  end
  if contains(text, "这桩差事已了") or contains(text, "把你请了出来") or
      contains(text, "请你离开工事") then
    return true
  end
  return contains(text, "斥候") and
    (contains(text, "回去复命") or contains(text, "已被击退") or
      contains(text, "可以回去") or contains(text, "复命") or
      contains(text, "收兵") or contains(text, "收工") or
      contains(text, "工事已守住") or contains(text, "任务结束") or
      contains(text, "功劳却没人记账"))
end

local function round_needs_return()
  return S.state == "moving" or S.state == "waiting_monster" or
    S.state == "id_collect" or S.state == "fighting" or
    S.state == "waiting_scout"
end

local function is_monster_spawn(text)
  if text == "" then return false end
  if contains(text, "沿着坡路登上了工事") then return true end
  local enemy_word = any(text, {
    "倭寇", "邪祟", "叛逆", "浪人", "东瀛", "敌人", "敌寇",
  })
  if not enemy_word then return false end
  return any(text, {
    "出现", "现身", "现出", "闯入", "闯进", "冲进", "进入", "钻入",
    "登上", "赶来", "来了", "袭来", "来袭", "走进", "出现在",
    "来到了", "不断有", "又有", "冒出", "登场", "闯入工事",
    "踏入工事", "登上工事", "冲上工事",
  })
end

local function is_target_gone(text)
  local enemy_word = any(text, {"倭寇", "邪祟", "叛逆", "浪人", "东瀛", "敌人", "敌寇"})
  return enemy_word and any(text, {
    "收刀退了下去", "退了下去", "退走了", "逃走了", "逃离了",
    "离开了", "不见了", "消失了",
  })
end

local function is_target_dead(text)
  return any(text, {"死了。", "已经死亡", "倒在地上"}) and
    not contains(text, "你死了")
end

-- 刷怪和斥候都是服务器主动推送。不要依赖上一阶段是否恰好变成
-- waiting_monster；若死亡回执和下一只怪在同一包，仍要立即接管。
local function begin_monster_from_push(text)
  if not is_monster_spawn(text) then return false end
  if S.state == "returning" or S.state == "reporting" or
      S.state == "next_wait" or S.state == "retry_wait" or
      S.state == "report_wait" then
    return false
  end
  if kill_limit_reached() then
    if S.state ~= "waiting_scout" then wait_for_scout_after_limit() end
    return true
  end
  if S.state == "id_collect" then return true end
  local marker = trim(text)
  if marker ~= "" and marker == S.last_spawn then return true end
  S.last_spawn = marker
  stop_fight_timer()
  S.state = "id_collect"
  S.id_collect = true
  S.target = nil
  note("收到刷怪，查询动态目标")
  send("id here")
  return true
end

local CN_DIGITS = {
  ["零"] = 0, ["〇"] = 0, ["一"] = 1, ["二"] = 2, ["两"] = 2,
  ["三"] = 3, ["四"] = 4, ["五"] = 5, ["六"] = 6, ["七"] = 7,
  ["八"] = 8, ["九"] = 9,
}

local CN_UNITS = { ["十"] = 10, ["百"] = 100, ["千"] = 1000,
  ["万"] = 10000, ["亿"] = 100000000 }

local function chinese_number(value)
  if type(value) ~= "string" then return nil end
  -- Keep Chinese UTF-8 characters intact; Lua 5.1 character classes are byte based.
  value = trim(value):gsub("[,%.]", "")
  if value == "" then return nil end
  local total, section, number, matched = 0, 0, 0, false
  -- Lua 5.1 has no utf8 library. Decode only the small UTF-8 subset needed here.
  local i = 1
  while i <= #value do
    local first = string.byte(value, i)
    local width = first < 128 and 1 or (first < 224 and 2 or (first < 240 and 3 or 4))
    local c = value:sub(i, i + width - 1)
    local digit = CN_DIGITS[c]
    local unit = CN_UNITS[c]
    if digit ~= nil then
      number = digit
      matched = true
    elseif unit then
      matched = true
      if unit < 10000 then
        section = section + (number == 0 and 1 or number) * unit
      else
        section = (section + number) * unit
        total = total + section
        section, number = 0, 0
      end
    end
    i = i + width
  end
  if not matched then return nil end
  return total + section + number
end

local function potential_from(text)
  local pos = text:find("潜能", 1, true)
  if pos then
    local tail = text:sub(pos)
    local n = tail:match("(%d+)%s*点") or tail:match("(%d+)")
    if n then return tonumber(n) end
    local marker = tail:find("提高了", 1, true)
    local cn
    if marker then
      local part = tail:sub(marker + #"提高了")
      local stop = part:find("点", 1, true)
      cn = trim(stop and part:sub(1, stop - 1) or part)
    end
    local parsed = chinese_number(cn)
    if parsed then return parsed end
  end
  local n = text:match("potential%s*[%+:：]?%s*(%d+)")
  return n and tonumber(n) or nil
end

local function parse_target(text)
  local candidates = {}
  for line in (text .. "\n"):gmatch("(.-)\n") do
    local name, rhs = line:match("^%s*(.-)%s*=%s*(.-)%s*$")
    if name and rhs and name ~= "" and not contains(name, "尸体") then
      local ids = {}
      for id in rhs:gmatch("[A-Za-z0-9_%-]+") do ids[#ids + 1] = id end
      local id = ids[1]
      if contains(name, "的") and #ids >= 2 then id = ids[2] end
      if id and not contains(id:lower(), "corpse") and
          not self_id(id, trim(name)) then
        candidates[#candidates + 1] = {name = trim(name), id = id}
      end
    end
  end

  if #candidates == 0 then return nil end

  -- 服务器通常把活动敌人列在本人之前。优先选敌对语义，
  -- 再选第一条活动对象；绝不选最后一条本人行。
  for i = 1, #candidates do
    local item = candidates[i]
    if any(item.name, {"倭寇", "邪祟", "叛逆", "浪人", "东瀛", "敌人", "敌寇"}) then
      return item.id
    end
  end
  if #candidates > 1 then return candidates[1].id end
  return candidates[1].id
end

local function handle_id_reply(text)
  if not S.id_collect or S.target ~= nil then return false end
  local id = parse_target(text)
  if not id then return false end
  S.target = id
  S.id_collect = false
  S.state = "fighting"
  note("动态目标：" .. id)
  send("kill " .. id)
  arm_fight_timer()
  return true
end

local function on_room_move(text)
  if S.state == "moving" then
    if S.move_step == 1 and contains(text, "碎石路一") then
      S.move_step = 2; send("east"); return true
    elseif S.move_step == 2 and contains(text, "碎石路二") then
      S.move_step = 3; send("north"); return true
    elseif S.move_step == 3 and contains(text, "西北工事") then
      S.move_step = 4; send("enter"); return true
    elseif S.move_step == 4 and (contains(text, "工事核心") or
        contains(text, "侧身进了工事") or contains(text, "进入工事")) then
      S.state = "waiting_monster"; S.move_step = 0; S.room = "core"; return true
    end
  elseif S.state == "returning" then
    if S.return_step == 1 and contains(text, "西北工事") then
      S.return_step = 2; S.room = "outer"; send("south"); return true
    elseif S.return_step == 2 and contains(text, "碎石路二") then
      S.return_step = 3; S.room = "path2"; send("west"); return true
    elseif S.return_step == 3 and contains(text, "碎石路一") then
      S.return_step = 4; S.room = "path1"; send("west"); return true
    elseif S.return_step == 4 and (contains(text, "寇岛入口") or contains(text, "倭寇营地")) then
      S.return_step = 5; S.room = "entrance"; S.state = "reporting"; send(CFG.REPORT); return true
    end
  end
  return false
end

local function handle_line(line, whole)
  if line == "" then return end

  if contains(line, "你死了") or
      contains(line, "你被抬进伤兵营") or
      contains(line, "你被人抬进伤兵营") or
      contains(line, "你昏迷了") or
      contains(line, "你已经昏迷") then
    stop_internal("人物死亡或被抬进伤兵营")
    return
  end

  -- 斥候是服务器主动推送。它的优先级高于战斗计时器，
  -- 命中后立即停招并退出核心，不等待下一次定时器。
  if is_scout(whole) and round_needs_return() then
    start_return(nil, whole)
    return
  end

  -- 先结算当前目标死亡，再处理同一回包里的下一只刷怪。
  if S.state == "fighting" and is_target_dead(line) then
    stop_fight_timer()
    S.stats.kills = S.stats.kills + 1
    S.kills_round = S.kills_round + 1
    S.target = nil
    S.last_spawn = ""
    if kill_limit_reached() then
      wait_for_scout_after_limit()
    else
      S.state = "waiting_monster"
    end
    return
  end

  if S.state == "fighting" and is_target_gone(line) then
    stop_fight_timer()
    S.target = nil
    S.last_spawn = ""
    S.state = "waiting_monster"
    note("当前倭寇退场，继续监听下一只刷怪")
    return
  end

  if S.state == "resting" then
    if contains(line, "翻了个身") then
      S.state = "asking"
      send(CFG.ASK)
      return
    end
    if any(line, {"没有军帐", "不能在这里搭军帐", "你没有军帐"}) then
      S.state = "asking"
      send(CFG.ASK)
      return
    end
  elseif S.state == "asking" then
    if accepted_fort(whole) then
      arm_round_guard()
      start_route()
      return
    end
    if any(whole, {"不是会员", "会员才能", "太快了", "时候未到"}) then
      note("接差失败：" .. trim(line))
      timer_on(CFG.NEXT_TIMER, "koudao_fort_retry", 5000, 1)
      S.state = "retry_wait"
      return
    end
  elseif S.state == "retry_wait" then
    return
  end

  if on_room_move(line) then return end

  if begin_monster_from_push(whole) then return end

  if S.state == "id_collect" then
    if handle_id_reply(line) then return end
  end

  if S.state == "fighting" then
    if any(line, {"这里没有这个人", "目标不存在", "没有这个人"}) then
      stop_fight_timer()
      S.state = "waiting_monster"
      S.target = nil
      S.last_spawn = ""
      return
    end
  end

  if S.state == "reporting" then
    local gain = potential_from(whole) or potential_from(line)
    if gain then
      stop_round_guard()
      S.stats.rounds = S.stats.rounds + 1
      S.stats.last_potential = gain
      S.stats.potential = S.stats.potential + gain
      note("第 " .. tostring(S.stats.rounds) .. " 趟完成，潜能 +" .. tostring(gain) ..
        "，累计 " .. tostring(S.stats.potential))
      timer_on(CFG.NEXT_TIMER, "koudao_fort_next", CFG.NEXT_GAP_MS, 1)
      S.state = "next_wait"
      return
    end
    if contains(line, "时候未到") then
      timer_on(CFG.NEXT_TIMER, "koudao_fort_retry_report", 5000, 1)
      S.state = "report_wait"
      return
    end
  end
end

function koudao_fort_next()
  if not S.active then return end
  start_next_round()
end

function koudao_fort_retry()
  if not S.active then return end
  S.state = "asking"
  send(CFG.ASK)
end

function koudao_fort_retry_report()
  if not S.active then return end
  S.state = "reporting"
  send(CFG.REPORT)
end

local function start()
  if S.active then note("已经在运行；请先输入 koudao stop") return end
  S.active = true
  local configured = get_var("koudao_pfm")
  if configured == "" then configured = get_var("pfm_now") end
  if configured ~= "" then S.combat_command = configured end
  reset_round_state()
  note("开始。每趟最多击杀 " .. tostring(S.kill_limit) ..
    " 只；请先站在寇岛入口，脚本会 rest → 接西北工事 → 进核心")
  send("rest")
end

local function status()
  note("version=" .. VERSION ..
    " active=" .. tostring(S.active) ..
    " state=" .. tostring(S.state) ..
    " round_kills=" .. tostring(S.kills_round) ..
    " kill_limit=" .. tostring(S.kill_limit) ..
    " rounds=" .. tostring(S.stats.rounds) ..
    " kills=" .. tostring(S.stats.kills) ..
    " potential=" .. tostring(S.stats.potential) ..
    " last=" .. tostring(S.stats.last_potential) ..
    " target=" .. tostring(S.target or "-"))
end

local function handle_send(command)
  local text = trim(clean(command))
  local lc = text:lower()
  if lc == "koudao start" or lc == "kdstart" then start(); return 0 end
  if lc == "koudao stop" or lc == "kdstop" then stop_internal("手动停止"); return 0 end
  if lc == "koudao status" or lc == "kdstatus" then status(); return 0 end
  return 1
end

local function handle_receive(first, second)
  -- Jiumeng supplies (visible, raw). Either projection can omit a line, so
  -- process both together. State transitions make duplicate lines idempotent.
  local visible = clean(first)
  local raw = clean(second)
  if raw ~= "" and visible ~= "" and raw ~= visible then
    visible = visible .. "\n" .. raw
  elseif visible == "" then
    visible = raw
  end
  if visible == "" then return 1 end
  if not S.active then return 1 end

  -- 先处理整包中的终结/刷怪事件，再逐行解析。这样即使 Jiumeng
  -- 把“死了 + 下一只怪”合在同一条回包，旧战斗定时器也会先被撤销。
  if S.state == "fighting" and is_target_dead(visible) then
    stop_fight_timer()
  end
  -- 斥候是全局服务器推送。只要脚本正在运行，就不受当前战斗阶段限制。
  if is_scout(visible) and round_needs_return() then
    note("收到斥候或工事结束回执，停止战斗并返回交差")
    start_return(nil, visible)
    return 1
  end
  -- 第二只怪常与上一只的死亡回执在同一包。先在整包层完成击杀
  -- 结算，再立即查询新目标；不依赖换行、提示符或 waiting_monster。
  if is_monster_spawn(visible) and
      S.state ~= "returning" and S.state ~= "reporting" and
      S.state ~= "next_wait" and S.state ~= "retry_wait" and
      S.state ~= "report_wait" then
    if S.state == "fighting" and is_target_dead(visible) then
      stop_fight_timer()
      S.stats.kills = S.stats.kills + 1
      S.kills_round = S.kills_round + 1
      S.target = nil
      S.last_spawn = ""
      if kill_limit_reached() then
        wait_for_scout_after_limit()
      else
        S.state = "waiting_monster"
      end
    end
    if begin_monster_from_push(visible) then return 1 end
  end
  -- Jiumeng passes the complete visible reply here. Parse the complete id here
  -- reply once, then process every line for passive server events.
  if S.state == "id_collect" and handle_id_reply(visible) then
    return 1
  end
  for line in (visible .. "\n"):gmatch("(.-)\n") do
    handle_line(line, visible)
  end
  -- 如果宿主把刷怪提示放在不可分行的 raw 回包里，逐行阶段可能没有
  -- 命中；循环结束后再用整包补一次，仍保持单次 id here。
  if is_monster_spawn(visible) and S.state ~= "id_collect" and
      trim(visible) ~= S.last_spawn then
    begin_monster_from_push(visible)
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
