local mp = require "mp"

------------------------------------------------------------
-- SETTINGS
------------------------------------------------------------

local NORMAL_SPEED    = 1.0
local DIALOGUE_SPEED  = 3.0
local SILENCE_SPEED   = 8.0   -- change to 6.0 if 8x stutters
local TOGGLE_SPEED    = 2.0

local HEAD_TIME       = 2.0   -- start 3x this many sec before subtitle
local TAIL_TIME       = 1.0   -- keep 3x this many sec after subtitle
local MIN_GAP         = 5.0   -- min silence before using 8x
local CHECK_INTERVAL  = 0.01  -- speed check interval (s)

local SPEED_COOLDOWN  = 0.05
local COOLDOWN_TICKS  = math.ceil(SPEED_COOLDOWN / CHECK_INTERVAL)

local SEEK_TIMEOUT    = 1.0
local DEBUG           = false

------------------------------------------------------------
-- STATE
------------------------------------------------------------

local subtitles        = {}
local selected_srt     = nil
local last_speed       = nil
local tick             = 0
local last_change_tick = -1000

local timer            = nil
local reload_timer     = nil
local seek_timer       = nil
local pending_reload   = false

local seeking          = false
local cached_paused    = false

local toggle_enabled   = false
local dialogue_locked  = false
local locked_subtitle  = nil

------------------------------------------------------------
-- HELPERS
------------------------------------------------------------

local function log(fmt, ...)
    if DEBUG then mp.msg.info(string.format(fmt, ...)) end
end

local function get_time_pos()
    local t = mp.get_property_number("time-pos")
    if type(t) ~= "number" then return nil end
    return t
end

------------------------------------------------------------
-- SPEED
------------------------------------------------------------

local function set_speed(speed)
    if last_speed == speed then return end
    if tick - last_change_tick < COOLDOWN_TICKS then return end

    mp.set_property_number("speed", speed)
    last_speed       = speed
    last_change_tick = tick
    log("SmartSpeed: SPEED %.1fx", speed)
end

local function reset_dialogue_lock()
    dialogue_locked = false
    locked_subtitle = nil
end

------------------------------------------------------------
-- TIME PARSING
------------------------------------------------------------

local function parse_time(value)
    local h, m, s, ms = value:match("(%d+):(%d+):(%d+)[,.](%d+)")
    if not h then return nil end

    h, m, s, ms = tonumber(h), tonumber(m), tonumber(s), tonumber(ms)
    local digits = #tostring(ms)

    if     digits == 1 then ms = ms * 100
    elseif digits == 2 then ms = ms * 10
    elseif digits >  3 then ms = math.floor(ms / (10 ^ (digits - 3)))
    end

    return h * 3600 + m * 60 + s + ms / 1000
end

------------------------------------------------------------
-- SRT LOADING
------------------------------------------------------------

local function load_srt(path)
    if not path then return false end

    local file, err = io.open(path, "rb")
    if not file then
        mp.msg.error("SmartSpeed: cannot open SRT: " .. tostring(err))
        return false
    end

    local content = file:read("*all")
    file:close()
    if not content then return false end

    content = content:gsub("^\239\187\191", "")
    content = content:gsub("\r\n", "\n"):gsub("\r", "\n")

    local parsed = {}
    for start_text, stop_text in
        content:gmatch("(%d+:%d+:%d+[,.]%d+)%s*%-%->%s*(%d+:%d+:%d+[,.]%d+)")
    do
        local s = parse_time(start_text)
        local e = parse_time(stop_text)
        if s and e and e > s then
            parsed[#parsed + 1] = { start = s, stop = e }
        end
    end

    table.sort(parsed, function(a, b) return a.start < b.start end)

    local clean = {}
    for _, item in ipairs(parsed) do
        local prev = clean[#clean]
        if not prev or item.start >= prev.stop then
            clean[#clean + 1] = item
        end
    end

    if #clean == 0 then
        mp.msg.error("SmartSpeed: NO SRT TIMINGS FOUND")
        return false
    end

    subtitles        = clean
    selected_srt     = path
    reset_dialogue_lock()
    last_speed       = nil
    last_change_tick = -1000

    mp.msg.info(string.format(
        "SmartSpeed: Loaded %d subtitles (HEAD %.1fs | TAIL %.1fs)",
        #subtitles, HEAD_TIME, TAIL_TIME
    ))
    return true
end

------------------------------------------------------------
-- BINARY SEARCH
------------------------------------------------------------

local function last_start_le(position)
    local lo, hi, best = 1, #subtitles, nil
    while lo <= hi do
        local mid = math.floor((lo + hi) / 2)
        if subtitles[mid].start <= position then
            best = mid
            lo = mid + 1
        else
            hi = mid - 1
        end
    end
    return best
end

local function first_start_gt(position)
    local i = last_start_le(position)
    if not i then
        return (#subtitles > 0) and 1 or nil
    end
    return (i < #subtitles) and (i + 1) or nil
end

local function find_active_subtitle(position)
    local i = last_start_le(position)
    if i and position < subtitles[i].stop then return i end
    return nil
end

local function find_next_subtitle(position)
    return first_start_gt(position)
end

local function find_head_subtitle(position)
    local i = first_start_gt(position)
    if not i then return nil end
    local sub = subtitles[i]
    if position >= sub.start - HEAD_TIME and position < sub.start then
        return i
    end
    return nil
end

local function find_tail_subtitle(position)
    local i = last_start_le(position)
    if not i then return nil end
    local sub = subtitles[i]
    if position >= sub.stop and position <= sub.stop + TAIL_TIME then
        return i
    end
    return nil
end

------------------------------------------------------------
-- DIALOGUE LOCK
------------------------------------------------------------

local function lock_dialogue(index)
    if not subtitles[index] then return end
    dialogue_locked = true
    locked_subtitle = index
    set_speed(DIALOGUE_SPEED)
end

------------------------------------------------------------
-- MAIN SPEED LOGIC
------------------------------------------------------------

local function update_speed()
    tick = tick + 1

    if toggle_enabled then
        set_speed(TOGGLE_SPEED)
        return
    end

    if #subtitles == 0 then
        reset_dialogue_lock()
        set_speed(NORMAL_SPEED)
        return
    end

    if seeking then return end
    if cached_paused then return end

    local position = get_time_pos()
    if not position then return end

    if dialogue_locked and locked_subtitle then
        local sub = subtitles[locked_subtitle]
        if sub and position < sub.stop + TAIL_TIME then
            set_speed(DIALOGUE_SPEED)
            return
        end
        reset_dialogue_lock()
    end

    local active = find_active_subtitle(position)
    if active then lock_dialogue(active); return end

    local head = find_head_subtitle(position)
    if head then lock_dialogue(head); return end

    local tail = find_tail_subtitle(position)
    if tail then lock_dialogue(tail); return end

    local next_index = find_next_subtitle(position)
    if not next_index then
        local last = subtitles[#subtitles]
        if position <= last.stop + TAIL_TIME then
            lock_dialogue(#subtitles)
            return
        end
        set_speed(SILENCE_SPEED)
        return
    end

    local next_sub  = subtitles[next_index]
    local prev_stop = (next_index > 1) and subtitles[next_index - 1].stop or 0
    local gap       = next_sub.start - prev_stop

    if gap > MIN_GAP then
        set_speed(SILENCE_SPEED)
    else
        set_speed(DIALOGUE_SPEED)
    end
end

------------------------------------------------------------
-- TIMERS
------------------------------------------------------------

local function stop_timer()
    if timer then timer:kill(); timer = nil end
end

local function start_timer()
    stop_timer()
    timer = mp.add_periodic_timer(CHECK_INTERVAL, update_speed)
end

------------------------------------------------------------
-- SEEK
------------------------------------------------------------

local function on_seek()
    seeking = true
    reset_dialogue_lock()

    if seek_timer then seek_timer:kill() end
    seek_timer = mp.add_timeout(SEEK_TIMEOUT, function()
        seek_timer = nil
        seeking    = false
    end)
end

local function on_playback_restart()
    if seek_timer then seek_timer:kill(); seek_timer = nil end
    seeking          = false
    last_change_tick = -1000
    update_speed()
end

------------------------------------------------------------
-- SRT RELOAD
------------------------------------------------------------

local function get_selected_external_srt()
    local tracks = mp.get_property_native("track-list")
    if type(tracks) ~= "table" then return nil end

    for _, track in ipairs(tracks) do
        if track.type == "sub"
            and track.selected
            and track["external-filename"]
        then
            local path = track["external-filename"]
            if tostring(path):lower():match("%.srt$") then
                return path
            end
        end
    end
    return nil
end

local function reload_srt(force)
    local path = get_selected_external_srt()
    if not path then return false end
    if force or path ~= selected_srt then
        return load_srt(path)
    end
    return true
end

local function schedule_reload(force)
    if reload_timer then
        reload_timer:kill()
        reload_timer = nil
    end
    pending_reload = true

    reload_timer = mp.add_timeout(0.5, function()
        reload_timer   = nil
        pending_reload = false

        if reload_srt(force) then
            reset_dialogue_lock()
            last_speed       = nil
            last_change_tick = -1000
            update_speed()
        end
    end)
end

------------------------------------------------------------
-- 2X TOGGLE (B KEY)
------------------------------------------------------------

local function toggle_two_x()
    toggle_enabled = not toggle_enabled
    reset_dialogue_lock()
    last_speed       = nil
    last_change_tick = -1000

    if toggle_enabled then
        set_speed(TOGGLE_SPEED)
        mp.osd_message("SmartSpeed: 2x ON", 1)
    else
        mp.osd_message("SmartSpeed: AUTO", 1)
    end
end

------------------------------------------------------------
-- EVENTS
------------------------------------------------------------

mp.register_event("file-loaded", function()
    seeking = false
    if seek_timer then seek_timer:kill(); seek_timer = nil end

    subtitles        = {}
    selected_srt     = nil
    toggle_enabled   = false
    reset_dialogue_lock()
    last_speed       = nil
    last_change_tick = -1000

    set_speed(NORMAL_SPEED)
    schedule_reload(true)
    start_timer()
end)

mp.register_event("seek", on_seek)
mp.register_event("playback-restart", on_playback_restart)

mp.register_event("end-file", function()
    stop_timer()

    if reload_timer then reload_timer:kill(); reload_timer = nil end
    if seek_timer   then seek_timer:kill();   seek_timer   = nil end

    pending_reload = false
    seeking        = false
    subtitles      = {}
    selected_srt   = nil
    toggle_enabled = false
    reset_dialogue_lock()
    last_speed       = nil
    last_change_tick = -1000

    set_speed(NORMAL_SPEED)
end)

mp.observe_property("sid", "native", function()
    reset_dialogue_lock()
    schedule_reload(true)
end)

mp.observe_property("track-list/count", "native", function()
    if not pending_reload then
        schedule_reload(true)
    end
end)

mp.observe_property("pause", "bool", function(_, v)
    cached_paused = v or false
end)

mp.add_key_binding("b", "toggle-2x", toggle_two_x)

------------------------------------------------------------
-- STARTUP
------------------------------------------------------------

cached_paused = mp.get_property_bool("pause", false)

mp.msg.info("SmartSpeed: LOADED")
mp.msg.info(string.format(
    "SmartSpeed: %.1fx dialogue | %.1fx silence | HEAD=%.1fs TAIL=%.1fs | cooldown=%d ticks",
    DIALOGUE_SPEED, SILENCE_SPEED, HEAD_TIME, TAIL_TIME, COOLDOWN_TICKS
))
