local mp = require "mp"

------------------------------------------------------------
-- SETTINGS
------------------------------------------------------------

local NORMAL_SPEED         = 1.0
local DIALOGUE_SPEED       = 3.0
local SILENCE_SPEED        = 6.0   -- 8.0 only if cache config is added
local MANUAL_SPEED         = 2.0

local HEAD_TIME            = 2.0   -- 3x starts this many sec before subtitle
local TAIL_TIME            = 1.0   -- 3x holds this many sec after subtitle
local MIN_GAP              = 5.0   -- silence speed only if full gap > this

local CHECK_INTERVAL       = 0.02  -- 50 Hz
local SPEED_COOLDOWN       = 0.10  -- min time between auto speed writes
local COOLDOWN_TICKS       = math.max(1, math.ceil(SPEED_COOLDOWN / CHECK_INTERVAL))

local SEEK_TIMEOUT         = 1.0
local RELOAD_DELAY         = 0.30

local MANUAL_STEP          = 0.5
local MIN_MANUAL_SPEED     = 0.5
local MAX_MANUAL_SPEED     = 16.0

local DEBUG                = false

------------------------------------------------------------
-- STATE
------------------------------------------------------------

local subtitles            = {}
local selected_srt         = nil
local update_speed

local timer                = nil
local reload_timer         = nil
local seek_timer           = nil
local pending_force_reload = false

local manual_mode          = false
local manual_speed         = MANUAL_SPEED
local seeking              = false
local paused               = false

local dialogue_locked      = false
local locked_subtitle      = nil

local tick                 = 0
local last_change_tick     = -1000

------------------------------------------------------------
-- HELPERS
------------------------------------------------------------

local function log(fmt, ...)
    if DEBUG then
        mp.msg.info(string.format(fmt, ...))
    end
end

local function fmt_speed(v)
    local s = string.format("%.2f", v)
    s = s:gsub("0+$", "")
    s = s:gsub("%.$", "")
    return s .. "x"
end

local function get_time_pos()
    local t = mp.get_property_number("time-pos")
    if type(t) ~= "number" then return nil end
    return t
end

------------------------------------------------------------
-- SPEED
------------------------------------------------------------

local function set_speed(speed, force)
    local current = mp.get_property_number("speed")

    if type(current) == "number"
        and math.abs(current - speed) < 0.001
    then
        return
    end

    if not force and tick - last_change_tick < COOLDOWN_TICKS then
        return
    end

    mp.set_property_number("speed", speed)
    last_change_tick = tick
    log("SmartSpeed: speed -> %.2fx", speed)
end

local function reset_dialogue_lock()
    dialogue_locked = false
    locked_subtitle = nil
end

------------------------------------------------------------
-- SRT TIME PARSING
------------------------------------------------------------

local function parse_time(value)
    local h, m, s, ms_text = value:match(
        "(%d+):(%d+):(%d+)[,.](%d+)"
    )

    if not h then return nil end

    local ms
    if #ms_text == 1 then
        ms = tonumber(ms_text) * 100
    elseif #ms_text == 2 then
        ms = tonumber(ms_text) * 10
    else
        ms = tonumber(ms_text:sub(1, 3))
    end

    return tonumber(h) * 3600
        + tonumber(m) * 60
        + tonumber(s)
        + ms / 1000
end

------------------------------------------------------------
-- SRT LOADING
------------------------------------------------------------

local function load_srt(path)
    local file, err = io.open(path, "rb")
    if not file then
        mp.msg.error("SmartSpeed: cannot open SRT: " .. tostring(err))
        return false
    end

    local content = file:read("*all")
    file:close()

    if not content then
        mp.msg.error("SmartSpeed: could not read SRT")
        return false
    end

    content = content:gsub("^\239\187\191", "")
    content = content:gsub("\r\n", "\n"):gsub("\r", "\n")

    local parsed = {}

    for start_text, stop_text in content:gmatch(
        "(%d+:%d+:%d+[,.]%d+)%s*%-%-%>%s*(%d+:%d+:%d+[,.]%d+)"
    ) do
        local start_time = parse_time(start_text)
        local stop_time  = parse_time(stop_text)

        if start_time and stop_time and stop_time > start_time then
            parsed[#parsed + 1] = {
                start = start_time,
                stop  = stop_time
            }
        end
    end

    table.sort(parsed, function(a, b)
        if a.start == b.start then
            return a.stop < b.stop
        end
        return a.start < b.start
    end)

    -- Merge overlapping/touching intervals instead of dropping them.
    local clean = {}

    for _, item in ipairs(parsed) do
        local previous = clean[#clean]

        if previous and item.start <= previous.stop then
            if item.stop > previous.stop then
                previous.stop = item.stop
            end
        else
            clean[#clean + 1] = {
                start = item.start,
                stop  = item.stop
            }
        end
    end

    if #clean == 0 then
        mp.msg.error("SmartSpeed: no valid SRT timings found")
        return false
    end

    subtitles    = clean
    selected_srt = path
    reset_dialogue_lock()

    mp.msg.info(string.format(
        "SmartSpeed: loaded %d intervals (head %.1fs / tail %.1fs)",
        #subtitles, HEAD_TIME, TAIL_TIME
    ))

    return true
end

local function get_selected_external_srt()
    local tracks = mp.get_property_native("track-list")
    if type(tracks) ~= "table" then return nil end

    for _, track in ipairs(tracks) do
        if track.type == "sub"
            and track.selected
            and track["external-filename"]
        then
            local path = tostring(track["external-filename"])
            if path:lower():match("%.srt$") then
                return path
            end
        end
    end

    return nil
end

local function clear_srt()
    subtitles    = {}
    selected_srt = nil
    reset_dialogue_lock()

    if not manual_mode then
        set_speed(NORMAL_SPEED, true)
    end
end

local function reload_srt(force)
    local path = get_selected_external_srt()

    if not path then
        clear_srt()
        return false
    end

    if force or path ~= selected_srt then
        if not load_srt(path) then
            clear_srt()
            return false
        end
    end

    return true
end

local function schedule_reload(force)
    pending_force_reload = pending_force_reload or force

    if reload_timer then
        reload_timer:kill()
        reload_timer = nil
    end

    reload_timer = mp.add_timeout(RELOAD_DELAY, function()
        reload_timer = nil

        local force_now = pending_force_reload
        pending_force_reload = false

        reload_srt(force_now)
        reset_dialogue_lock()
        last_change_tick = -1000
        update_speed()
    end)
end

------------------------------------------------------------
-- BINARY SEARCH
------------------------------------------------------------

local function last_start_at_or_before(position)
    local low, high, best = 1, #subtitles, nil

    while low <= high do
        local mid = math.floor((low + high) / 2)

        if subtitles[mid].start <= position then
            best = mid
            low  = mid + 1
        else
            high = mid - 1
        end
    end

    return best
end

local function find_active_subtitle(position)
    local index = last_start_at_or_before(position)
    if index and position < subtitles[index].stop then
        return index
    end
    return nil
end

local function find_next_subtitle(position)
    local index = last_start_at_or_before(position)

    if not index then
        return (#subtitles > 0) and 1 or nil
    end

    if index < #subtitles then
        return index + 1
    end

    return nil
end

local function find_head_subtitle(position)
    local index = find_next_subtitle(position)
    if not index then return nil end

    local subtitle = subtitles[index]

    if position >= subtitle.start - HEAD_TIME
        and position < subtitle.start
    then
        return index
    end

    return nil
end

local function find_tail_subtitle(position)
    local index = last_start_at_or_before(position)
    if not index then return nil end

    local subtitle = subtitles[index]

    if position >= subtitle.stop
        and position <= subtitle.stop + TAIL_TIME
    then
        return index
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
    set_speed(DIALOGUE_SPEED, true)
end

------------------------------------------------------------
-- MAIN SPEED LOGIC
------------------------------------------------------------

update_speed = function()
    tick = tick + 1

    if manual_mode then
        return
    end

    if #subtitles == 0 then
        reset_dialogue_lock()
        set_speed(NORMAL_SPEED, true)
        return
    end

    if seeking or paused then
        return
    end

    if mp.get_property_bool("paused-for-cache", false) then
        return
    end

    local position = get_time_pos()
    if not position then
        return
    end

    -- Hold 3x until locked subtitle stop + TAIL_TIME.
    if dialogue_locked and locked_subtitle then
        local locked = subtitles[locked_subtitle]

        if locked and position < locked.stop + TAIL_TIME then
            set_speed(DIALOGUE_SPEED, false)
            return
        end

        reset_dialogue_lock()
    end

    local active = find_active_subtitle(position)
    if active then
        lock_dialogue(active)
        return
    end

    local head = find_head_subtitle(position)
    if head then
        lock_dialogue(head)
        return
    end

    local tail = find_tail_subtitle(position)
    if tail then
        lock_dialogue(tail)
        return
    end

    local next_index = find_next_subtitle(position)

    -- After the final subtitle's tail: silence speed.
    if not next_index then
        set_speed(SILENCE_SPEED, false)
        return
    end

    -- Before the first subtitle: long intro uses silence speed.
    if next_index == 1 then
        local intro_gap = subtitles[1].start - position
        if intro_gap > MIN_GAP then
            set_speed(SILENCE_SPEED, false)
        else
            set_speed(DIALOGUE_SPEED, false)
        end
        return
    end

    local next_subtitle = subtitles[next_index]
    local previous_stop = subtitles[next_index - 1].stop
    local full_gap      = next_subtitle.start - previous_stop

    if full_gap > MIN_GAP then
        set_speed(SILENCE_SPEED, false)
    else
        set_speed(DIALOGUE_SPEED, false)
    end
end

------------------------------------------------------------
-- TIMERS
------------------------------------------------------------

local function stop_timer()
    if timer then
        timer:kill()
        timer = nil
    end
end

local function start_timer()
    stop_timer()
    timer = mp.add_periodic_timer(CHECK_INTERVAL, update_speed)
end

------------------------------------------------------------
-- SEEK / PLAYBACK RESTART
------------------------------------------------------------

local function on_seek()
    seeking = true
    reset_dialogue_lock()

    if seek_timer then
        seek_timer:kill()
        seek_timer = nil
    end

    seek_timer = mp.add_timeout(SEEK_TIMEOUT, function()
        seek_timer = nil
        seeking = false
        last_change_tick = -1000
        update_speed()
    end)
end

local function on_playback_restart()
    if seek_timer then
        seek_timer:kill()
        seek_timer = nil
    end

    seeking = false
    reset_dialogue_lock()
    last_change_tick = -1000
    update_speed()
end

------------------------------------------------------------
-- MANUAL SPEED MODE
------------------------------------------------------------

local function set_manual_speed(v)
    v = math.max(MIN_MANUAL_SPEED, math.min(MAX_MANUAL_SPEED, v))
    manual_mode  = true
    manual_speed = v
    reset_dialogue_lock()
    set_speed(v, true)
    mp.osd_message("SmartSpeed: manual " .. fmt_speed(v), 1)
end

local function adjust_manual_speed(delta)
    local base = manual_mode
        and manual_speed
        or (mp.get_property_number("speed") or MANUAL_SPEED)

    set_manual_speed(base + delta)
end

local function toggle_manual_mode()
    manual_mode = not manual_mode
    reset_dialogue_lock()

    if manual_mode then
        manual_speed = MANUAL_SPEED
        set_speed(manual_speed, true)
        mp.osd_message("SmartSpeed: manual " .. fmt_speed(manual_speed), 1)
    else
        last_change_tick = -1000
        mp.osd_message("SmartSpeed: auto", 1)
        update_speed()
    end
end

------------------------------------------------------------
-- EVENTS
------------------------------------------------------------

mp.register_event("file-loaded", function()
    if seek_timer then
        seek_timer:kill()
        seek_timer = nil
    end

    seeking     = false
    paused      = mp.get_property_bool("pause", false)
    manual_mode = false

    subtitles    = {}
    selected_srt = nil
    reset_dialogue_lock()
    last_change_tick = -1000

    set_speed(NORMAL_SPEED, true)
    schedule_reload(true)
    start_timer()
end)

mp.register_event("seek", on_seek)
mp.register_event("playback-restart", on_playback_restart)

mp.observe_property("sid", "native", function()
    schedule_reload(true)
end)

mp.observe_property("track-list/count", "native", function()
    schedule_reload(false)
end)

mp.observe_property("pause", "bool", function(_, value)
    paused = value == true

    if not paused and not seeking then
        update_speed()
    end
end)

mp.register_event("end-file", function()
    stop_timer()

    if reload_timer then
        reload_timer:kill()
        reload_timer = nil
    end

    if seek_timer then
        seek_timer:kill()
        seek_timer = nil
    end

    pending_force_reload = false
    seeking     = false
    paused      = false
    manual_mode = false

    subtitles    = {}
    selected_srt = nil
    reset_dialogue_lock()
    last_change_tick = -1000

    set_speed(NORMAL_SPEED, true)
end)

------------------------------------------------------------
-- KEY BINDINGS
------------------------------------------------------------

local bind = mp.add_forced_key_binding or mp.add_key_binding

bind("b",  "smartspeed-toggle-manual", toggle_manual_mode)
bind("]",  "smartspeed-speed-up",   function() adjust_manual_speed( MANUAL_STEP) end)
bind("[",  "smartspeed-speed-down", function() adjust_manual_speed(-MANUAL_STEP) end)
bind("BS", "smartspeed-speed-1x",   function() set_manual_speed(1.0) end)

------------------------------------------------------------
-- STARTUP
------------------------------------------------------------

paused = mp.get_property_bool("pause", false)
mp.msg.info("SmartSpeed: loaded")
mp.msg.info(string.format(
    "SmartSpeed: %s dialogue | %s silence | B = %s manual",
    fmt_speed(DIALOGUE_SPEED),
    fmt_speed(SILENCE_SPEED),
    fmt_speed(MANUAL_SPEED)
))
