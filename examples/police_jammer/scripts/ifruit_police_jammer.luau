-- ifruit_police_jammer.luau: game side of the iFruit "Police Jammer" app.
--
-- Install: copy this file into VISE's scripts/ folder (hot-reloads in game).
-- Keep the file name: the phone app looks for scripts/.data/ifruit_police_jammer.json.
--
-- What it does
--   * Watches the player's wanted incidents. When a new one appears it switches
--     that incident's police dispatch off for a random delay, then back on.
--   * During that delay, police already nearby ignore the call as well, unless
--     one of them can see the player when a crime happens.
--   * Level 1 delays 5-15 s. Each upgrade raises both ends of the range.
--   * Upgrades are charged to the BuckMe bank with VISE::_ADD_CASH.
--   * Level and stats are kept inside each story save.
--   * The iFruit app sends commands through VISE's menu command mailbox and
--     reads "status" from this script's storage file.

local MENU_ID = "ifruit_police_jammer"
local BANK_PATHSET = 0x545AA73A -- PATHSET_PLAYER_CURRENCY_BANK (BuckMe)

-- { minimum seconds, maximum seconds } per level, and the price of each upgrade.
local TIERS = { { 5, 15 }, { 7, 25 }, { 9, 40 }, { 11, 60 }, { 13, 90 }, { 15, 120 } }
local COSTS = { 7500, 25000, 75000, 225000, 650000 } -- each about three times the last

-- true: cops already in the area do not answer a jammed call.
-- false: a jam only stops new units from being sent.
local NEARBY_COPS_IGNORE_CALL = true
-- true: cops respond after all when one of them sees you commit a crime.
-- false: nothing brings nearby cops over while a jam runs.
local EYEWITNESS_COPS_RESPOND = true
local COP_VIEW_DEGREES = 90 -- how far off a cop's facing direction still counts as seeing you

local INCIDENT_SLOTS = 3
local SCAN_MS = 250
local CMD_MS = 200
local STATUS_MS = 2000
local GONE_S = 2 -- an incident must be missing this long before it counts as over
local REASSERT_S = 1 -- how often an active jam repeats its "dispatch off" calls
local MAX_RESTORE_TRIES = 120 -- one try a second
local MAX_STEP_S = 2 -- longest time one scan may take off a jam

type Jam = { remaining: number, length: number, missing: number, since_assert: number, tries: number }
-- missing: seconds off the list. calm: seconds listed with no wanted level.
type Seen = { missing: number, calm: number }

local function log(text: string)
    vise.log("police jammer: " .. text)
end

local function number_or(value: any, fallback: number): number
    if type(value) == "number" and value == value and value >= 0 then
        return value
    end
    return fallback
end

-- Progress lives inside each story save, so every save has its own level and
-- loading an older save rewinds the upgrade together with the money.
local SAVE_NAME = "iFruit Police Jammer"
type Progress = { level: number, enabled: boolean, calls: number, seconds: number, spent: number, moved: boolean }

local function new_progress(): Progress
    -- level is 0-based; seconds is the length of the most recent jam; moved
    -- marks the save that took over the level from before 0.6.0.
    return { level = 0, enabled = true, calls = 0, seconds = 0, spent = 0, moved = false }
end

local function encode(p: Progress): string
    return string.format("v=1;level=%d;enabled=%d;calls=%d;seconds=%.1f;spent=%d;moved=%d", p.level,
        if p.enabled then 1 else 0, p.calls, p.seconds, p.spent, if p.moved then 1 else 0)
end

local function valid_level(value: any): number
    return math.clamp(math.floor(number_or(value, 0)), 0, #TIERS - 1)
end

local function decode(text: string): Progress
    local raw: { [string]: number? } = {}
    for key, value in string.gmatch(text, "(%a+)=([%d%.]+)") do
        raw[key] = tonumber(value)
    end
    return {
        level = valid_level(raw.level),
        enabled = raw.enabled ~= 0,
        calls = math.floor(number_or(raw.calls, 0)),
        seconds = number_or(raw.seconds, 0),
        spent = math.floor(number_or(raw.spent, 0)),
        moved = raw.moved == 1,
    }
end

-- The level every save shared before 0.6.0. The phone offers to move it into
-- one save; the offer ends once a save holding it has been loaded.
local old: any = nil
if vise.storage.get("old_level_moved") ~= true then
    old = vise.storage.get("progress")
    if type(old) ~= "table" then
        old = {
            level = vise.storage.get("level"),
            calls = vise.storage.get("calls"),
            seconds = vise.storage.get("seconds"),
            spent = vise.storage.get("spent"),
        }
    end
    if valid_level(old.level) == 0 then
        old = nil
    end
end

local state = new_progress()
local save_generation: number? = nil -- which load state belongs to; nil while the save cannot be used

local jams: { [number]: Jam } = {}
local seen: { [number]: Seen } = {} -- incidents already jammed
local last_seq = -1
local beat = 0
local message = ""
local message_id = 0

local function say(text: string)
    message = text
    message_id += 1
end

-- Small LCG so the script does not depend on a math.random seed.
local rng_state = math.floor(vise.time.clock() * 1000) % 2147483646 + 1
local function roll_between(lo: number, hi: number): number
    rng_state = (rng_state * 48271) % 2147483647
    return math.floor((lo + (hi - lo) * rng_state / 2147483647) * 10 + 0.5) / 10
end

-- Cal's messages. Add, remove or reword lines freely. "%d" is the jam length in
-- seconds (CAL_UP) or the new level (CAL_PAID), and may be left out.
local CAL_UP = {
    "Jammer's up. You got %d seconds, use 'em.",
    "Their dispatch is down for %d seconds. Move!",
    "I'm in their radios. %d seconds, man. Go!",
    "Somebody called it in. I'm holding 'em for %d seconds.",
    "Heard you on the scanner. Bought you %d seconds.",
    "All they're getting is static. %d seconds, starting now.",
    "What did you do?! Never mind. %d seconds.",
    "Blocking the call. Be gone in %d seconds.",
    "%d seconds of dead air. You're welcome.",
    "Signal's scrambled for %d seconds. Don't stand around!",
}
local CAL_DOWN = {
    "That's it, jammer's down. Cops are coming.",
    "Signal's gone. Dispatch is back up. Get outta there!",
    "I can't hold it any longer. They can hear again.",
    "Time's up. Their radios are live.",
    "Jammer's cooked. Tell me you're already gone.",
    "They're back on the air and they're talking about you.",
    "I'm out. Units are getting the call now.",
    "Scanner just lit up. Run!",
    "That's all I got. You're on your own.",
    "Dispatch is back. I was never here.",
}
local CAL_PAID = {
    "Got your money. Jammer's level %d now.",
    "Payment's in. You're on level %d.",
    "New parts are in. Level %d, and don't ask where I got 'em.",
    "Pleasure doing business. Level %d is live.",
    "Soldered it myself. Level %d. Don't drop it.",
    "Level %d. They won't know what hit their radios.",
}
local CAL_MAXED = {
    "That's level %d. Best I can build, man.",
    "Level %d. There's nothing left to upgrade.",
    "Maxed out at level %d. Now they're really gonna be looking for us.",
}

local CAL_PICTURE = "ifruit_police_jammer/cal.png" -- inside scripts/; swap it for any square PNG up to 512 px
local cal_picture: string? = nil
local cal_picture_tried = false

local function cal_picture_key(): string?
    if not cal_picture_tried then
        cal_picture_tried = true
        local ok, key, why = pcall(vise.gameui.picture_load, CAL_PICTURE, "ifruit_jammer_cal")
        if ok and type(key) == "string" then
            cal_picture = key
        else
            log("Cal's picture not loaded: " .. tostring(if ok then why else key))
        end
    end
    return cal_picture
end

-- Deals lines like a shuffled deck: every line once before any comes back, and
-- never the same one twice in a row across a reshuffle.
local decks: { [{ string }]: { string } } = {}
local last_line: { [{ string }]: string } = {}
local function next_line(lines: { string }): string
    local deck = decks[lines]
    if deck == nil or #deck == 0 then
        deck = table.clone(lines)
        decks[lines] = deck
    end
    rng_state = (rng_state * 48271) % 2147483647
    local index = rng_state % #deck + 1
    if deck[index] == last_line[lines] and #deck > 1 then
        index = index % #deck + 1
    end
    local line = table.remove(deck, index) :: string
    last_line[lines] = line
    return line
end

-- A HUD card that looks like a text from Cal. It is not stored in the Messages
-- app: VISE can only add the game's own messages there, for good, with no alert.
local function cal_says(lines: { string }, number: number?)
    local line = next_line(lines)
    local body = if number ~= nil then string.format(line, math.floor(number + 0.5)) else line
    if type(vise.gameui) ~= "table" or not vise.gameui.available() then
        log("GameUI bridge unavailable; could not show: " .. body)
        return
    end
    local ok, id, why = pcall(vise.gameui.notice, "card", "Cal", body, cal_picture_key(), 8)
    if ok and type(id) == "number" then
        return
    end
    log("card refused, using a tip: " .. tostring(if ok then why else id))
    ok, id, why = pcall(vise.gameui.notice, "tip", "", "Cal: " .. body, nil, 8)
    if not ok or type(id) ~= "number" then
        log("tip refused: " .. tostring(if ok then why else id) .. " | " .. body)
    end
end

-- Seconds since the previous scan, on the game's own timer so that a jam does
-- not run out behind the pause menu. Falls back to the real clock.
local last_game: number? = nil
local last_clock = vise.time.clock()
local function step_seconds(): number
    local clock = vise.time.clock()
    local real = clock - last_clock
    last_clock = clock
    local ok, ms = pcall(vise.native.call, "MISC::GET_GAME_TIMER", "->i32")
    local game: number? = if ok and type(ms) == "number" and ms > 0 then ms / 1000 else nil
    local step = if game ~= nil and last_game ~= nil then game - last_game else real
    last_game = game
    return math.clamp(step, 0, MAX_STEP_S)
end

local function natives_ready(): boolean
    return vise.native.available()
        and vise.native.resolve("LAW::_SET_INCIDENT_DISPATCH_ENABLED") ~= nil
        and vise.native.resolve("LAW::_GET_WANTED_INCIDENT_FOR_PED") ~= nil
end

local function player_ped(): any?
    local ok, ped = pcall(vise.native.call, "PLAYER::PLAYER_PED_ID", "->h")
    if ok and vise.native.handle_valid(ped) then
        return ped
    end
    return nil
end

-- Both natives take the incident id on 1.0.2.1 (SET_DISPATCH_COPS_FOR_PLAYER no
-- longer takes a player index). They return nothing, so success here only means
-- the calls did not raise an error, not that the game held units back.
local function set_dispatch(id: number, allowed: boolean): boolean
    local law_ok, law_err = pcall(vise.native.call, "LAW::_SET_INCIDENT_DISPATCH_ENABLED", "i32,b->", id, allowed)
    local cops_ok, cops_err = pcall(vise.native.call, "PLAYER::SET_DISPATCH_COPS_FOR_PLAYER", "i32,b->", id, allowed)
    if not law_ok or not cops_ok then
        log(string.format("incident %d | dispatch %s failed | LAW: %s | PLAYER: %s", id,
            if allowed then "on" else "off", tostring(law_err or "ok"), tostring(cops_err or "ok")))
    end
    return law_ok and cops_ok
end

local function ask(native: string, signature: string, ...: any): any
    local ok, value = pcall(vise.native.call, native, signature, ...)
    return if ok then value else nil
end

-- Handles of the people near the player (about 50-66 m, at most 32), or nil and
-- why. The native gives a pointer to a script array: count at +0x08, element
-- size at +0x10, 16-byte handles from +0x28. It is only valid in this tick.
local function nearby_peds(ped: any): ({ string }?, string?)
    local out = buffer.create(8)
    local ok, err = pcall(vise.native.call, "PED::GET_PED_NEARBY_PEDS", "h,buf,i32->", ped, out, -1)
    if not ok then
        return nil, tostring(err)
    end
    local low, high = buffer.readu32(out, 0), buffer.readu32(out, 4)
    if low == 0 and high == 0 then
        return {}, nil
    end
    local address = string.format("0x%08X%08X", high, low)
    local head = vise.memory.read(address, 0x28)
    if head == nil then
        return nil, "the list is not readable"
    end
    local count = buffer.readu32(head, 0x08)
    if count == 0 then
        return {}, nil
    end
    if count > 32 or buffer.readu32(head, 0x10) ~= 0x10 then
        return nil, "the list has an unexpected shape"
    end
    local all = vise.memory.read(address, 0x28 + count * 0x10)
    if all == nil then
        return nil, "the list is not readable"
    end
    local handles: { string } = {}
    for i = 0, count - 1 do
        local handle = buffer.readstring(all, 0x28 + i * 0x10, 0x10)
        if handle ~= ped and vise.native.handle_valid(handle) then
            table.insert(handles, handle)
        end
    end
    return handles, nil
end

-- How many living cops are near, and how many of them have the player in view.
local view_error_logged = false
local function cops_in_view(ped: any): (number, number)
    local called, handles, why = pcall(nearby_peds, ped)
    if not called or handles == nil then
        if not view_error_logged then
            view_error_logged = true
            log("cannot check which cops see you: " .. tostring(if called then why else handles))
        end
        return 0, 0
    end
    local near, seeing = 0, 0
    for _, other in handles :: { string } do
        if ask("ENTITY::DOES_ENTITY_EXIST", "h->b", other) == true
            and ask("PED::_IS_PED_A_COP", "h->b", other) == true
            and ask("ENTITY::IS_ENTITY_DEAD", "h->b", other) == false then
            near += 1
            if ask("PED::IS_PED_FACING_PED", "h,h,f32->b", other, ped, COP_VIEW_DEGREES) == true
                and ask("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,b,b->b", other, ped, false, false) == true then
                seeing += 1
            end
        end
    end
    return near, seeing
end

-- A cop who sees a crime does not need the radio. A crime is the moment a jam
-- starts, the wanted score going up, or the player shooting. Walking past a cop
-- during a jam is not one.
local spotted = false
local jam_just_started = false
local last_score: number? = nil
local function update_spotted(ped: any)
    if next(jams) == nil then
        spotted, jam_just_started, last_score = false, false, nil
        return
    end
    if ped == nil or spotted or not (NEARBY_COPS_IGNORE_CALL and EYEWITNESS_COPS_RESPOND) then
        return
    end
    local score = ask("LAW::GET_WANTED_SCORE", "h->i32", ped)
    local crime = if jam_just_started then "call came in"
        elseif type(score) == "number" and last_score ~= nil and score > last_score then "new crime"
        elseif ask("PED::IS_PED_SHOOTING", "h->b", ped) == true then "shooting"
        else nil
    jam_just_started = false
    if type(score) == "number" then
        last_score = score
    end
    if crime == nil then
        return
    end
    local near, seeing = cops_in_view(ped)
    spotted = seeing > 0
    if near > 0 or crime == "call came in" then
        log(string.format("%s | cops nearby: %d | can see you: %d | %s", crime, near, seeing,
            if spotted then "they may respond" else "they do not get the call"))
    end
end

-- Dispatch only covers units that get sent. Cops already nearby come on their
-- own, so unless one saw it they are told to ignore the player while a jam
-- runs. Repeated every scan, and kept track of so that it is always undone.
local ignored_ped: any = nil
local function update_nearby_cops(ped: any)
    local want = NEARBY_COPS_IGNORE_CALL and not spotted and next(jams) ~= nil
    if ignored_ped ~= nil and (not want or (ped ~= nil and ped ~= ignored_ped)) then
        local asked, exists = pcall(vise.native.call, "ENTITY::DOES_ENTITY_EXIST", "h->b", ignored_ped)
        if asked and not exists then
            ignored_ped = nil
        elseif pcall(vise.native.call, "PLAYER::SET_POLICE_IGNORE_PLAYER", "h,b->", ignored_ped, false) then
            ignored_ped = nil
            log(if spotted then "nearby cops react: one saw you" else "nearby cops react again")
        end
    end
    if want and ped ~= nil and (ignored_ped == nil or ignored_ped == ped) then
        local ok, why = pcall(vise.native.call, "PLAYER::SET_POLICE_IGNORE_PLAYER", "h,b->", ped, true)
        if ignored_ped == nil then
            log(if ok then "nearby cops ignore the call" else "nearby cops could not be told to ignore the call: " .. tostring(why))
        end
        if ok then
            ignored_ped = ped
        end
    end
end

local function wanted_level(ped: any): number?
    local ok, level = pcall(vise.native.call, "PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", ped)
    return if ok and type(level) == "number" then level else nil
end

-- The player's incident ids, or nil when the game could not be asked.
local function current_incidents(ped: any): { [number]: boolean }?
    local found: { [number]: boolean } = {}
    for slot = 0, INCIDENT_SLOTS - 1 do
        local ok, id = pcall(vise.native.call, "LAW::_GET_WANTED_INCIDENT_FOR_PED", "h,i32,b->i32", ped, slot, true)
        if not ok or type(id) ~= "number" then
            return nil
        end
        if id >= 0 then
            found[id] = true
        end
    end
    return found
end

-- Puts the progress into the next story save the game makes.
local function save_progress(): boolean
    if save_generation == nil then
        return false
    end
    local ok, set, why = pcall(vise.gameui.save_set, SAVE_NAME, save_generation, encode(state))
    if ok and set == true then
        return true
    end
    log("progress not kept: " .. tostring(if ok then why else set))
    return false
end

local function publish_status()
    beat += 1
    local range = TIERS[state.level + 1]
    vise.storage.set("status", {
        beat = beat,
        ack = last_seq,
        level = state.level + 1,
        levels = #TIERS,
        enabled = state.enabled,
        min_s = range[1],
        max_s = range[2],
        cost = COSTS[state.level + 1] or 0,
        calls = state.calls,
        seconds = state.seconds,
        spent = state.spent,
        ready = save_generation ~= nil,
        offer = if old ~= nil and not state.moved and valid_level(old.level) > state.level then valid_level(old.level) + 1 else 0,
        message = message,
        message_id = message_id,
    })
end

local function release_all()
    for id in jams do
        set_dispatch(id, true)
    end
    table.clear(jams)
    spotted = false
    update_nearby_cops(nil)
end

-- Follows the story save: a new generation means the player loaded one.
local last_save_problem = ""
local function save_problem(text: string)
    if text ~= last_save_problem then
        last_save_problem = text
        if text ~= "" then
            log("save data: " .. text)
        end
    end
end

local loaded_generation: number? = nil
local function follow_save()
    if type(vise.gameui) ~= "table" or type(vise.gameui.save_get) ~= "function" then
        save_problem("this VISE cannot store data in saves")
        return
    end
    local ok, generation, payload, why = pcall(vise.gameui.save_get, SAVE_NAME)
    if not ok or type(generation) ~= "number" then
        save_problem("not available: " .. tostring(if ok then payload else generation))
        save_generation = nil
        return
    end
    if generation == loaded_generation then
        return
    end
    if loaded_generation ~= nil then
        release_all()
        table.clear(seen)
    end
    loaded_generation = generation
    state = if type(payload) == "string" then decode(payload) else new_progress()
    if why == "not_read" then
        -- The save may hold a level that could not be read, so leave it alone.
        save_generation = nil
        save_problem("this save's data could not be read; load it again")
    else
        save_generation = generation
        save_problem("")
    end
    if state.moved and old ~= nil then
        old = nil
        vise.storage.set("old_level_moved", true)
    end
    log(string.format("save loaded: level %d (%s)", state.level + 1,
        if type(payload) == "string" then "from this save" else "no jammer data in this save"))
    publish_status()
end

-- delta 0 only reads. Returns nil when the bank is not there (still loading).
local function bank(delta: number): number?
    local ok, balance = pcall(vise.native.call, "VISE::_ADD_CASH", "u32,i64->i64", BANK_PATHSET, delta)
    if ok and type(balance) == "number" and balance >= 0 then
        return balance
    end
    return nil
end

local function upgrade()
    local cost = COSTS[state.level + 1]
    if cost == nil then
        say("Jammer is fully upgraded")
        return
    end
    -- Make sure the save takes data before any money moves.
    if not save_progress() then
        say("Save not ready. Nothing charged")
        return
    end
    local before = bank(0)
    if before == nil then
        say("Cannot read your BuckMe balance")
        return
    end
    if before < cost then
        say(string.format("BuckMe is $%d short", cost - before))
        return
    end
    bank(-cost)
    local after = bank(0)
    if after ~= before - cost then
        -- Give back whatever was taken, so a failed payment never costs money.
        local taken = if after ~= nil then before - after else 0
        local refunded = taken <= 0 or bank(taken) == before
        log(string.format("payment check failed: before=%d cost=%d after=%s refunded=%s",
            before, cost, tostring(after), tostring(refunded)))
        say(if after ~= nil and refunded then "Payment failed. Nothing charged" else "Payment failed. Check BuckMe")
        return
    end
    state.level += 1
    state.spent += cost
    save_progress()
    say(string.format("Jammer upgraded to level %d", state.level + 1))
    log(string.format("level %d, paid %d", state.level + 1, cost))
    cal_says(if COSTS[state.level + 1] == nil then CAL_MAXED else CAL_PAID, state.level + 1)
end

local function move_old_level()
    if old == nil or valid_level(old.level) <= state.level then
        say("No old level to move")
        return
    end
    local before = state
    state = {
        level = valid_level(old.level),
        enabled = before.enabled,
        calls = before.calls + math.floor(number_or(old.calls, 0)),
        seconds = if before.calls > 0 then before.seconds else number_or(old.seconds, 0),
        spent = before.spent + math.floor(number_or(old.spent, 0)),
        moved = true,
    }
    if not save_progress() then
        state = before
        say("Save not ready. Try again")
        return
    end
    say(string.format("Level %d moved to this save", state.level + 1))
    log(string.format("old shared level %d moved into this save", state.level + 1))
end

local function set_enabled(on: boolean)
    state.enabled = on
    if not on then
        release_all()
    end
    say(if on then "Jammer on" else "Jammer off")
    save_progress()
end

local function field(raw: string, name: string): string?
    return string.match(raw, '"' .. name .. '"%s*:%s*"([^"]*)"')
end

-- The sequence number of a command meant for this script, or nil.
local function command_seq(raw: any): number?
    if type(raw) ~= "string" or field(raw, "menu_id") ~= MENU_ID then
        return nil
    end
    return tonumber(string.match(raw, '"seq"%s*:%s*(%d+)'))
end

local function poll_command()
    local raw = vise.menu.poll_cmd()
    local seq = command_seq(raw)
    if seq == nil or seq == last_seq then
        return
    end
    last_seq = seq
    follow_save()
    local item = field(raw :: string, "item_id")
    if item == "on" or item == "off" then
        set_enabled(item == "on")
    elseif item == "toggle" then
        set_enabled(not state.enabled)
    elseif item == "upgrade" then
        upgrade()
    elseif item == "move" then
        move_old_level()
    end
    -- Anything else ("cancel") only replaces a command the app gave up on.
    publish_status()
end

local function start_jam(id: number, wanted: number?)
    local range = TIERS[state.level + 1]
    local length = roll_between(range[1], range[2])
    if not set_dispatch(id, false) then
        set_dispatch(id, true)
        return
    end
    jams[id] = { remaining = length, length = length, missing = 0, since_assert = 0, tries = 0 }
    jam_just_started = true
    state.calls += 1
    state.seconds = length
    save_progress()
    publish_status()
    log(string.format("incident %d | jam started | %.1fs | wanted_level=%s", id, length, tostring(wanted)))
    cal_says(CAL_UP, length)
end

-- Switches dispatch back on. Keeps the jam for another try if the calls fail.
local function end_jam(id: number, jam: Jam, why: string, wanted: number?)
    if not set_dispatch(id, true) then
        jam.tries += 1
        if jam.tries < MAX_RESTORE_TRIES then
            jam.remaining, jam.since_assert = 1, 0
            return
        end
        log(string.format("incident %d | ERROR: gave up switching dispatch back on", id))
    end
    jams[id] = nil
    log(string.format("incident %d | dispatch back on | %s | jammed %.1fs of %.1fs | wanted_level=%s", id, why,
        jam.length - math.max(0, jam.remaining), jam.length, tostring(wanted)))
    if why == "time is up" and wanted ~= 0 then
        cal_says(CAL_DOWN, nil)
    end
end

local last_wanted: number? = nil
local last_pursuers: number? = nil
-- Logs changes in how many cops are chasing, as evidence of whether a jam works.
local function log_pursuers(ped: any)
    if ped == nil or (next(jams) == nil and (last_pursuers or 0) == 0) then
        return
    end
    local ok, count = pcall(vise.native.call, "LAW::_GET_NUM_LAW_PURSUERS", "h->u32", ped)
    if ok and type(count) == "number" and count ~= last_pursuers then
        log(string.format("cops chasing: %s -> %d | jam active: %s", tostring(last_pursuers or "?"), count, tostring(next(jams) ~= nil)))
        last_pursuers = count
    end
end

local function scan_incidents(): any
    if not natives_ready() then
        return nil
    end
    local step = step_seconds()
    local ped = player_ped()
    local found = if ped ~= nil then current_incidents(ped) else nil
    local wanted = if ped ~= nil then wanted_level(ped) else nil
    if wanted ~= nil and wanted ~= last_wanted then
        if last_wanted ~= nil then
            log(string.format("wanted level %d -> %d | jam active: %s", last_wanted, wanted, tostring(next(jams) ~= nil)))
        end
        last_wanted = wanted
    end

    -- Running jams are timed even while the player or incidents cannot be read.
    for id, jam in jams do
        jam.remaining -= step
        if found ~= nil then
            jam.missing = if found[id] then 0 else jam.missing + step
        end
        if jam.remaining <= 0 then
            end_jam(id, jam, "time is up", wanted)
        elseif jam.missing >= GONE_S then
            end_jam(id, jam, "incident is over", wanted)
        else
            jam.since_assert += step
            if jam.since_assert >= REASSERT_S then
                jam.since_assert = 0
                set_dispatch(id, false)
            end
        end
    end

    if found == nil then
        return ped
    end
    for id, record in seen do
        record.missing = if found[id] then 0 else record.missing + step
        -- The game can keep a finished incident listed at wanted level 0. Getting
        -- wanted again on it is a new police response, so it earns a new jam.
        local calm_before = record.calm
        if wanted == 0 and jams[id] == nil then
            record.calm += step
        elseif wanted ~= nil then
            record.calm = 0
        end
        if record.missing >= GONE_S or (calm_before >= GONE_S and wanted ~= nil and wanted > 0) then
            seen[id] = nil
        end
    end
    if state.enabled then
        for id in found do
            if seen[id] == nil then
                seen[id] = { missing = 0, calm = 0 }
                start_jam(id, wanted)
            end
        end
    end
    return ped
end

local function scan()
    follow_save()
    local ped = scan_incidents()
    update_spotted(ped)
    update_nearby_cops(ped)
    log_pursuers(ped)
end

-- Ignore the command already on disk when the script (re)loads.
last_seq = command_seq(vise.menu.poll_cmd()) or -1

vise.timer.every(SCAN_MS, scan)
vise.timer.every(CMD_MS, poll_command)
vise.timer.every(STATUS_MS, publish_status)
vise.on_unload(release_all)

publish_status()
log("ready")
