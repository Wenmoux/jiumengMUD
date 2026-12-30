-- [INPUT]: 接收新版 on_frame 文本帧，读取插件 cfg，调用 mud_send、mud_timer 和 mud_log。
-- [OUTPUT]: 提供 study start/stop/status，按技能上限逐项请教并记录受阻原因。
-- [POS]: fy26-junmxiao 的通用技能学习入口；不写死角色、等级或客户端路径。
-- [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

-- 风云2026 技能学习 · Jiumeng V2 Lua 插件
--
-- Commands:
--   study start    读取技能表和研究上限后逐项请教
--   study stop     停止当前队列
--   study status   显示版本、当前技能、完成数和阻塞原因
--
-- Optional host variables:
--   study_skills   竖线分隔的技能 ID；未配置时采用 skills 回包中的全部技能
--   study_teachers 竖线分隔 skill=teacher；未配置技能使用 study_teacher
--   study_teacher  通用师傅；未配置时停止并提示
--   study_amount   每次请教潜能上限，默认 1000
--   study_gap_ms   下一步延迟，默认 900

local VERSION = "2026.12.30.3"

local CFG = {
  STATUS = "skills",
  LIMIT_TIMER = "skill_study_limit",
  NEXT_TIMER = "skill_study_next",
  GAP_MS = 900,
  AMOUNT = 1000,
  DEFAULT_TEACHER = "",
  DEFAULT_SKILLS = "",
}

local S = {
  active = false,
  state = "idle",
  skills = {},
  current = {},
  caps = {},
  teachers = {},
  index = 1,
  lessons = 0,
  completed = 0,
  blocked = "",
  last = "",
}

local function trim(v)
  if type(v) ~= "string" then return "" end
  return v:gsub("^%s+", ""):gsub("%s+$", "")
end

local function clean(value)
  if type(value) ~= "string" then return "" end
  local escape = string.char(27)
  local bell = string.char(7)
  value = value:gsub("\r", "")
  value = value:gsub(escape .. "%[[0-9;?]*[ -/]*[@-~]", "")
  return value:gsub(escape .. "%][^" .. bell .. "]*" .. bell, "")
end

local function note(v)
  mud_log("[技能学习] " .. tostring(v))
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

local function get_var(name)
  local value = mud_get(name)
  return type(value) == "string" and trim(value) or ""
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

local function split_list(value)
  local out = {}
  for item in (value .. "|"):gmatch("(.-)|") do
    item = trim(item)
    if item ~= "" then out[#out + 1] = item end
  end
  return out
end

local function load_teachers()
  S.teachers = {}
  local raw = get_var("study_teachers")
  for pair in (raw .. "|"):gmatch("(.-)|") do
    local skill, teacher = pair:match("^%s*([%a%-]+)%s*=%s*(.-)%s*$")
    if skill and teacher and teacher ~= "" then S.teachers[skill] = teacher end
  end
end

local function teacher_for(skill)
  if S.teachers[skill] then return S.teachers[skill] end
  local configured = get_var("study_teacher")
  if configured ~= "" then return configured end
  return CFG.DEFAULT_TEACHER
end

local function amount()
  local n = tonumber(get_var("study_amount"))
  if n and n >= 1 then return math.floor(n) end
  return CFG.AMOUNT
end

local function gap()
  local n = tonumber(get_var("study_gap_ms"))
  if n and n >= 300 then return math.floor(n) end
  return CFG.GAP_MS
end

local function parse_skills(text)
  local seen = {}
  for _, skill in ipairs(S.skills) do seen[skill] = true end
  for skill, level in text:gmatch("%(([a-z][a-z%-]*)%)%s*[^\n]*%s(%d+)%s*/") do
    S.current[skill] = tonumber(level)
    if not seen[skill] then
      S.skills[#S.skills + 1] = skill
      seen[skill] = true
    end
  end
end

local function parse_cap(text, skill)
  local cap = text:match("最高等级为%s*(%d+)")
  if cap then S.caps[skill] = tonumber(cap) end
end

local function ensure_skill_list()
  local raw = get_var("study_skills")
  if raw ~= "" then S.skills = split_list(raw) else S.skills = {} end
end

local function next_skill()
  while S.index <= #S.skills do
    local skill = S.skills[S.index]
    local level = S.current[skill] or 0
    local cap = S.caps[skill]
    if cap and level >= cap then
      S.completed = S.completed + 1
      S.index = S.index + 1
    else
      return skill
    end
  end
  return nil
end

local function stop_internal(reason)
  timer_off(CFG.LIMIT_TIMER)
  timer_off(CFG.NEXT_TIMER)
  S.active = false
  S.state = "idle"
  S.blocked = reason or "手动停止"
  note("停止：" .. S.blocked .. "；完成=" .. tostring(S.completed) .. "/" .. tostring(#S.skills) .. "，请教=" .. tostring(S.lessons))
end

local function request_cap(skill)
  S.state = "reading_limit"
  S.last = "research " .. skill .. " with limit"
  send(S.last)
end

local function request_skills()
  S.state = "reading_skills"
  S.last = CFG.STATUS
  send(CFG.STATUS)
end

local function teach_next()
  if not S.active then return end
  local skill = next_skill()
  if not skill then stop_internal("目标技能已达到研究上限"); return end
  local teacher = teacher_for(skill)
  if teacher == "" then
    stop_internal("请先设置 study_teacher 或 study_teachers")
    return
  end
  S.state = "teaching"
  S.last = "learn " .. skill .. " from " .. teacher .. " with " .. tostring(amount())
  send(S.last)
end

function skill_study_next()
  if S.active then teach_next() end
end

local function start()
  if S.active then note("已经在运行；请先输入 study stop"); return end
  S.active = true
  S.state = "reading_skills"
  S.skills, S.current, S.caps, S.index = {}, {}, {}, 1
  S.lessons, S.completed = 0, 0
  S.blocked, S.last = "", ""
  load_teachers()
  ensure_skill_list()
  note("开始；目标技能=" .. tostring(#S.skills) .. "（未配置时自动读取 skills 全部项目）")
  request_skills()
end

local function status()
  local skill = S.skills[S.index] or "-"
  note("version=" .. VERSION .. " active=" .. tostring(S.active) ..
    " state=" .. tostring(S.state) .. " skill=" .. skill ..
    " level=" .. tostring(S.current[skill] or "?") .. "/" .. tostring(S.caps[skill] or "?") ..
    " completed=" .. tostring(S.completed) .. "/" .. tostring(#S.skills) ..
    " lessons=" .. tostring(S.lessons) .. " blocked=" .. tostring(S.blocked or "-"))
end

local function handle_send(command)
  local text = trim(clean(command)):lower()
  if text == "study start" then start(); return 0 end
  if text == "study stop" then stop_internal("手动停止"); return 0 end
  if text == "study status" then status(); return 0 end
  return 1
end

local function handle_receive(first, second)
  local text = clean(first)
  local raw = clean(second)
  if raw ~= "" and raw ~= text then text = text .. "\n" .. raw end
  if text == "" or not S.active then return 1 end

  if S.state == "reading_skills" and text:find("你的技能表", 1, true) then
    parse_skills(text)
    S.index = 1
    request_cap(S.skills[S.index])
    return 1
  end

  if S.state == "reading_limit" then
    local skill = S.skills[S.index]
    if skill then parse_cap(text, skill) end
    if text:find("最高等级为", 1, true) or text:find("没有这项技能", 1, true) then
      S.index = S.index + 1
      if S.index <= #S.skills then request_cap(S.skills[S.index]) else S.index = 1; teach_next() end
    end
    return 1
  end

  if S.state == "teaching" then
    local skill = S.skills[S.index]
    if text:find("进步了", 1, true) then
      S.lessons = S.lessons + 1
      S.current[skill] = (S.current[skill] or 0) + 1
      timer_on(CFG.NEXT_TIMER, "skill_study_next", gap())
      return 1
    end
    if text:find("你听了", 1, true) and not text:find("进步了", 1, true) then
      S.lessons = S.lessons + 1
      S.current[skill] = (S.current[skill] or 0) + 1
      timer_on(CFG.NEXT_TIMER, "skill_study_next", gap())
      return 1
    end
    if text:find("你要向谁求教", 1, true) or text:find("这里没有", 1, true) or
       text:find("没有这个人", 1, true) or text:find("无法向", 1, true) or
       text:find("火候不够", 1, true) or text:find("基础不够", 1, true) or
       text:find("潜能不够", 1, true) or text:find("战斗中", 1, true) then
      stop_internal("请教受阻：" .. trim(text):sub(-120))
      return 1
    end
    if text:find("太累", 1, true) or text:find("现在正忙", 1, true) then
      timer_on(CFG.NEXT_TIMER, "skill_study_next", math.max(gap(), 3000))
      return 1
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
