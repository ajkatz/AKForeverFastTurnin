-- AKForeverFastTurnin scenario tests. Run from the repo root:  lua tests/run.lua
-- Every scenario loads a fresh copy of the addon (the real Quests.lua and Core.lua) into a small
-- stand-in for the client and fails if the addon raised any Lua error.

local failures, passed = {}, 0

local function check(condition, message)
    if not condition then
        error(message or "check failed", 2)
    end
end

local function equal(actual, expected, what)
    if actual ~= expected then
        error((what or "value") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
    end
end

local function plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- A fresh client. opts:
--   items = { [item id or name] = how many are in the bags }
--   repeatable = { [quest id] = true }      what C_QuestLog.IsRepeatableQuest answers
--   db = the saved table from last session
--   secret = a value issecretvalue() says yes to
--   without = { "C_GossipInfo", ... }       calls this client does not have
local function client(opts)
    opts = opts or {}
    local env = setmetatable({}, { __index = _G })
    env._G = env
    env.printed, env.calls, env.errors = {}, {}, {}
    env.print = function(...)
        local parts = {}
        for i = 1, select("#", ...) do
            parts[#parts + 1] = tostring((select(i, ...)))
        end
        env.printed[#env.printed + 1] = plain(table.concat(parts, " "))
    end
    local function call(name, ...)
        local parts = { name }
        for i = 1, select("#", ...) do
            parts[#parts + 1] = tostring((select(i, ...)))
        end
        env.calls[#env.calls + 1] = table.concat(parts, " ")
    end
    env.now = 100
    env.GetTime = function() return env.now end
    env.date = function() return "12:00:00" end
    env.issecretvalue = function(value) return opts.secret ~= nil and value == opts.secret end
    env.SlashCmdList = {}
    env.AKForeverFastTurninDB = opts.db
    env.items = opts.items or {}
    env.repeatable = opts.repeatable or {}
    env.shift = false
    env.IsShiftKeyDown = function() return env.shift end
    env.C_Item = { GetItemCount = function(what) return env.items[what] or 0 end }
    env.C_QuestLog = { IsRepeatableQuest = function(id) return env.repeatable[id] == true end }
    -- the kind the game gives a quest (5 = Recurring: Blizzard's own windows draw the blue mark for it)
    env.kinds = opts.kinds or {}
    env.C_QuestInfoSystem = { GetQuestClassification = function(id) return env.kinds[id] or 7 end }

    -- the NPC's list (the gossip window), the older greeting window, and the open quest window
    env.gossip = { active = {}, available = {}, options = {} } -- options: the things to say (talker below)
    env.npcName = "Velarok Windblade"
    env.UnitName = function(unit) return unit == "npc" and env.npcName or nil end
    env.instance = false -- inside a dungeon or raid?
    env.IsInInstance = function() return env.instance, env.instance and "party" or "none" end
    env.Enum = { GossipOptionStatus = { Available = 0, Unavailable = 1, Locked = 2, AlreadyComplete = 3 },
        GossipOptionRecFlags = { QuestLabelPrepend = 1, PlayMovieLabelPrepend = 2 },
        QuestFrequency = { Default = 0, Daily = 1, Weekly = 2, ResetByScheduler = 3 },
        QuestClassification = { Important = 0, Legendary = 1, Recurring = 5, Normal = 7 } }
    env.greeting = { active = {}, available = {} }
    env.quest = nil -- { id, title, completable, choices, money, autoAccept }
    env.npc = {}    -- what the "server" does when a call is made (see dokimi below)
    local function react(name, ...)
        if env.npc[name] then
            env.npc[name](...)
        end
    end
    env.C_GossipInfo = {
        GetActiveQuests = function() return env.gossip.active end,
        GetAvailableQuests = function() return env.gossip.available end,
        SelectActiveQuest = function(id) call("gossip.SelectActiveQuest", id); react("selectActive", id) end,
        SelectAvailableQuest = function(id) call("gossip.SelectAvailableQuest", id); react("selectAvailable", id) end,
        GetOptions = function() return env.gossip.options end,
        -- (what the line's own button calls in Blizzard's window: the line's place on the page)
        SelectOptionByIndex = function(index) call("gossip.SelectOptionByIndex", index); react("say", index) end,
        -- (id, "", true: what the Accept button of Blizzard's "are you sure" dialog calls)
        SelectOption = function(id, words, confirmed) call("gossip.SelectOption", id, words, confirmed); react("confirm", id, confirmed) end,
    }
    -- one-shot timers: env.runTimers() runs the ones asked for so far
    env.timers = {}
    env.C_Timer = { After = function(_, fn) env.timers[#env.timers + 1] = fn end }
    env.runTimers = function()
        local due = env.timers
        env.timers = {}
        for _, fn in ipairs(due) do fn() end
    end
    -- Blizzard's "are you sure" dialog: env.popupShown = it is on screen
    env.UIParent, env.popup, env.popupShown = {}, {}, false
    env.popups = {} -- [dialog name] = true: that dialog of Blizzard's is on screen
    env.StaticPopup_FindVisible = function(which)
        return ((which == "GOSSIP_CONFIRM" and env.popupShown) or env.popups[which]) and env.popup or nil
    end
    -- a merchant: env.wares[index] = { id, name, price (gold, in copper) }. env.buy(index, count) is the
    -- player buying something Blizzard asks about first ("Are you sure you wish to exchange...?");
    -- env.buy(index, count, true): Blizzard buys without asking. Either way Blizzard's function has run,
    -- and whatever was hooked onto it runs after.
    env.wares, env.hooks = {}, {}
    env.MerchantFrame = {}
    env.MerchantFrame_ConfirmExtendedItemCost = function() end
    env.hooksecurefunc = function(name, fn) env.hooks[name] = fn end
    env.GetMerchantItemLink = function(index)
        local ware = env.wares[index]
        return ware and ("|cffffffff|Hitem:" .. ware.id .. "::::::::|h[" .. ware.name .. "]|h|r") or nil
    end
    env.C_MerchantFrame = { GetItemInfo = function(index)
        local ware = env.wares[index]
        return ware and { name = ware.name, price = ware.price or 0 } or nil
    end }
    env.BuyMerchantItem = function(index, count) call("BuyMerchantItem", index, count) end
    env.buy = function(index, count, direct)
        if direct then
            env.BuyMerchantItem(index, count)
        else
            env.MerchantFrame.itemIndex, env.MerchantFrame.count = index, count
            env.popups.CONFIRM_PURCHASE_TOKEN_ITEM = true
        end
        if env.hooks.MerchantFrame_ConfirmExtendedItemCost then
            env.hooks.MerchantFrame_ConfirmExtendedItemCost()
        end
    end
    env.GetNumActiveQuests = function() return #env.greeting.active end
    env.GetNumAvailableQuests = function() return #env.greeting.available end
    env.GetActiveTitle = function(i) return env.greeting.active[i].title, env.greeting.active[i].isComplete end
    env.GetActiveQuestID = function(i) return env.greeting.active[i].questID end
    env.GetAvailableTitle = function(i) return env.greeting.available[i].title end
    env.GetAvailableQuestInfo = function(i)
        local quest = env.greeting.available[i]
        return false, quest.frequency or 0, quest.repeatable, false, quest.questID
    end
    env.QuestIsDaily = function() return env.quest and env.quest.daily or false end
    env.QuestIsWeekly = function() return env.quest and env.quest.weekly or false end
    env.SelectActiveQuest = function(i) call("greeting.SelectActiveQuest", i) end
    env.SelectAvailableQuest = function(i) call("greeting.SelectAvailableQuest", i) end

    env.GetQuestID = function() return env.quest and env.quest.id or 0 end
    env.GetTitleText = function() return env.quest and env.quest.title or "" end
    env.IsQuestCompletable = function() return env.quest and env.quest.completable or false end
    env.GetNumQuestChoices = function() return env.quest and env.quest.choices or 0 end
    env.GetQuestMoneyToGet = function() return env.quest and env.quest.money or 0 end
    env.QuestGetAutoAccept = function() return env.quest and env.quest.autoAccept or false end
    env.AcceptQuest = function() call("AcceptQuest"); react("accept") end
    env.AcknowledgeAutoAcceptQuest = function() call("AcknowledgeAutoAcceptQuest") end
    env.CompleteQuest = function() call("CompleteQuest"); react("complete") end
    env.GetQuestReward = function(choice) call("GetQuestReward", choice); react("reward") end
    -- "<name> is starting <quest>. Would you like to as well?" - the game's question when someone in the
    -- party starts an escort, and Blizzard's dialog for it
    env.ConfirmAcceptQuest = function() call("ConfirmAcceptQuest") end
    env.StaticPopup_Hide = function(which)
        call("StaticPopup_Hide", which)
        if env.popups then env.popups[which] = nil end
    end

    -- frames: the first is the addon's event frame (env.frame); a Button is its "Accept from now on"
    -- button (env.button: shown, text, scripts.OnClick / OnUpdate, anchor = what it hangs under)
    env.CreateFrame = function(kind)
        local frame = { events = {}, scripts = {}, shown = true, kind = kind }
        function frame:RegisterEvent(event) self.events[event] = true end
        function frame:SetScript(what, fn)
            self.scripts[what] = fn
            if what == "OnEvent" then self.script = fn end
        end
        function frame:Show() self.shown = true end
        function frame:Hide() self.shown = false end
        function frame:IsShown() return self.shown end
        function frame:SetText(words) self.text = words end
        function frame:SetPoint(_, relative) self.anchor = relative end
        setmetatable(frame, { __index = function() return function() end end })
        if kind == "Button" then
            env.button = frame
        else
            env.frame = env.frame or frame
        end
        return frame
    end
    env.fire = function(event, ...)
        if env.frame and env.frame.events[event] and env.frame.script then
            local ok, err = pcall(env.frame.script, env.frame, event, ...)
            if not ok then
                env.errors[#env.errors + 1] = tostring(err)
            end
        end
    end
    for _, name in ipairs(opts.without or {}) do
        env[name] = false -- (a plain false: the lookup must not fall through to anything)
    end

    local ns = {}
    for _, file in ipairs({ "Quests.lua", "Core.lua" }) do
        local chunk = assert(loadfile(file, "t", env))
        chunk("AKForeverFastTurnin", ns)
    end
    env.ns = ns
    env.fire("ADDON_LOADED", "AKForeverFastTurnin")
    env.slash = function(text)
        env.SlashCmdList["AKFOREVERFASTTURNIN"](text or "")
    end
    return env, ns
end

local current -- the client of the running scenario, for the error check

local function scenario(name, fn)
    current = nil
    local ok, err = xpcall(fn, debug.traceback)
    if ok and current and #current.errors > 0 then
        ok, err = false, "addon raised errors:\n      " .. table.concat(current.errors, "\n      ")
    end
    if ok then
        passed = passed + 1
        print("  ok    " .. name)
    else
        failures[#failures + 1] = name
        print("  FAIL  " .. name .. "\n      " .. tostring(err):gsub("\n", "\n      "))
    end
end

local function start(opts)
    local env, ns = client(opts)
    current = env
    return env, ns
end

local function count(env, text)
    local n = 0
    for _, line in ipairs(env.calls) do
        if line == text or line:sub(1, #text + 1) == text .. " " then
            n = n + 1
        end
    end
    return n
end

local function printed(env, text)
    for _, line in ipairs(env.printed) do
        if line:find(text, 1, true) then
            return true
        end
    end
    return false
end

-- Dokimi, as far as this addon can tell: an NPC window that lists the "A Sealed Crate" quests, takes a
-- crate for each one handed in, and offers the quest again afterwards. opts.offers = the quests on offer
-- (default: all eight), opts.closes = the window does not come back after Accept or after the reward
-- (you have to talk to the NPC again: env.talk()).
local SEALED_ORDER = { 91899, 91900, 91901, 91902, 91904, 91905, 91906, 91907 }

local function dokimi(env, opts)
    opts = opts or {}
    local sealed = env.ns.Quests.sealed
    local log, offers = {}, {}
    for _, id in ipairs(opts.offers or SEALED_ORDER) do
        offers[id] = true
    end
    env.handed, env.questLog = 0, log
    local function show()
        env.quest = nil
        env.gossip.active, env.gossip.available = {}, {}
        for _, id in ipairs(opts.offers or SEALED_ORDER) do
            if log[id] then
                table.insert(env.gossip.active, { questID = id, title = "A Sealed Crate",
                    isComplete = (env.items[sealed[id].item] or 0) > 0, repeatable = false })
            elseif offers[id] then
                table.insert(env.gossip.available, { questID = id, title = "A Sealed Crate", repeatable = false })
            end
        end
        env.fire("GOSSIP_SHOW")
    end
    local function back()
        if opts.closes then
            env.quest = nil
            env.fire("QUEST_FINISHED")
        else
            show()
        end
    end
    env.npc.selectAvailable = function(id)
        env.quest = { id = id, title = "A Sealed Crate" }
        env.fire("QUEST_DETAIL")
    end
    env.npc.accept = function()
        log[env.quest.id] = true
        back()
    end
    env.npc.selectActive = function(id)
        env.quest = { id = id, title = "A Sealed Crate", completable = (env.items[sealed[id].item] or 0) > 0 }
        env.fire("QUEST_PROGRESS")
    end
    env.npc.complete = function()
        env.quest.choices = 0
        env.fire("QUEST_COMPLETE")
    end
    env.npc.reward = function()
        local id = env.quest.id
        env.items[sealed[id].item] = env.items[sealed[id].item] - 1
        log[id], env.handed = nil, env.handed + 1
        back()
    end
    env.talk = show
end

print("AKForeverFastTurnin tests")

scenario("Dokimi with a sealed crate in the bags: the quest is picked, accepted and handed in without a click", function()
    local env = start({ items = { [248765] = 1 } })
    dokimi(env)
    env.talk()
    equal(env.handed, 1, "crates handed in")
    equal(env.items[248765], 0, "the crate is gone")
    equal(next(env.questLog), nil, "nothing left in the quest log")
    equal(table.concat(env.calls, ", "),
        "gossip.SelectAvailableQuest 91899, AcceptQuest, gossip.SelectActiveQuest 91899, CompleteQuest, GetQuestReward 0",
        "exactly the clicks a person makes, in their order")
end)

scenario("a Notarized Shipping Container - an empty crate with a Forged Delivery Receipt on it (the user: \"the auto turn in is not working for the notarized shipping containers with dokimi\"): Dokimi's \"Crate Return\" is picked, accepted and handed in like a sealed crate, and left alone without a container", function()
    local RETURN, CONTAINER = 93862, 262917
    local env = start({ items = { [CONTAINER] = 2 } })
    dokimi(env, { offers = { RETURN } })
    env.talk()
    equal(env.handed, 2, "both containers")
    equal(env.items[CONTAINER], 0)
    equal(count(env, "gossip.SelectAvailableQuest 93862"), 2)
    equal(count(env, "GetQuestReward"), 2)
    equal(env.ns.Quests.sealed[RETURN].name, "Notarized Shipping Container")
    equal(env.ns.Quests.sealed[RETURN].confirmed, true, "its item was read from a quest database: not looked for by name")

    -- no container in the bags: the quest is not picked up
    env = start()
    dokimi(env, { offers = { RETURN } })
    env.talk()
    equal(count(env, "gossip.SelectAvailableQuest"), 0)
    equal(count(env, "AcceptQuest"), 0)
    -- a sealed crate next to it still goes its own way
    env = start({ items = { [CONTAINER] = 1, [248765] = 1 } })
    dokimi(env, { offers = { 91899, RETURN } })
    env.talk()
    equal(env.handed, 2, "the crate and the container")
end)

scenario("several sealed crates go one after another while the window keeps coming back, and it stops when they run out", function()
    local env = start({ items = { [248765] = 3, [248771] = 2 } })
    dokimi(env)
    env.talk()
    equal(env.handed, 5, "all five")
    equal(env.items[248765], 0); equal(env.items[248771], 0)
    equal(count(env, "AcceptQuest"), 5); equal(count(env, "GetQuestReward"), 5)
    equal(next(env.questLog), nil, "and no quest picked up that cannot be handed in")
    local calls = #env.calls
    env.talk()
    equal(#env.calls, calls, "talking to Dokimi with no crate left does nothing")
end)

scenario("a window that closes after every step: talking to the NPC again carries on where it stopped", function()
    local env = start({ items = { [248766] = 2 } })
    dokimi(env, { closes = true })
    env.talk()
    equal(count(env, "AcceptQuest"), 1, "first talk: accepted"); equal(env.handed, 0)
    env.talk()
    equal(env.handed, 1, "second talk: handed in")
    env.talk(); env.talk()
    equal(env.handed, 2, "and the second crate the same way")
end)

scenario("a sealed crate quest for a crate you do not hold is not accepted: the quest log is not filled with them", function()
    local env = start({ items = { [248766] = 1 } }) -- a Journeyman crate, and all eight on offer
    dokimi(env)
    env.talk()
    equal(env.handed, 1)
    equal(count(env, "gossip.SelectAvailableQuest"), 1, "only one quest was opened")
    equal(count(env, "gossip.SelectAvailableQuest 91900"), 1, "the Journeyman one")

    env = start()
    dokimi(env)
    env.talk()
    equal(#env.calls, 0, "no crate at all: nothing is touched")

    -- opened by hand without the crate: the Accept button is the player's
    env.quest = { id = 91899, title = "A Sealed Crate" }
    env.fire("QUEST_DETAIL")
    equal(count(env, "AcceptQuest"), 0)
end)

scenario("the four crates whose item number is not confirmed are found by their name as well", function()
    local env = start({ items = { ["Sealed Expert Crate"] = 1 } })
    equal(env.ns.Holding(91901), true, "by name"); equal(env.ns.Holding(91906), true, "(white and green share the name)")
    equal(env.ns.Holding(91902), false, "an Artisan crate is another thing")
    env = start({ items = { [248768] = 1 } })
    equal(env.ns.Holding(91902), true, "by the number it should have")
    -- the confirmed ones go by number only: the name is shared by the white and the green crate
    env = start({ items = { ["Sealed Apprentice Crate"] = 1 } })
    equal(env.ns.Holding(91899), false, "a confirmed crate is not guessed from a name")
    equal(env.ns.Holding(12345), nil, "any other quest: not known, and not in the way")
end)

scenario("any repeatable quest at any NPC: the list's own flag or the quest log's word counts, and a quest that is neither is left alone", function()
    local env = start({ repeatable = { [7002] = true } })
    env.gossip.available = {
        { questID = 7000, title = "A proper quest", repeatable = false },
        { questID = 7001, title = "Cloth for the cause", repeatable = true },
    }
    env.fire("GOSSIP_SHOW")
    equal(table.concat(env.calls, ", "), "gossip.SelectAvailableQuest 7001", "the one the list marks as repeatable")

    env = start({ repeatable = { [7002] = true } })
    env.gossip.available = { { questID = 7000, title = "A proper quest" }, { questID = 7002, title = "More cloth" } }
    env.fire("GOSSIP_SHOW")
    equal(table.concat(env.calls, ", "), "gossip.SelectAvailableQuest 7002", "the one the quest log calls repeatable")

    -- the quest windows themselves
    env = start({ repeatable = { [7002] = true } })
    env.quest = { id = 7000, title = "A proper quest", completable = true, choices = 0 }
    env.fire("QUEST_DETAIL"); env.fire("QUEST_PROGRESS"); env.fire("QUEST_COMPLETE")
    equal(#env.calls, 0, "an ordinary quest is the player's, every step of it")
    env.quest = { id = 7002, title = "More cloth", completable = true, choices = 0 }
    env.fire("QUEST_DETAIL"); env.fire("QUEST_PROGRESS"); env.fire("QUEST_COMPLETE")
    equal(table.concat(env.calls, ", "), "AcceptQuest, CompleteQuest, GetQuestReward 0")
end)

-- An NPC with a hand-in that comes again and is never in the quest log: picked from the list, the game
-- asks "do you have it?" at once, takes `need` of the item and offers the quest again. row = what the
-- list says about the quest (repeatable, frequency).
local function collector(env, id, title, item, need, row)
    env.handed = 0
    local function show()
        env.quest = nil
        env.gossip.active = {}
        env.gossip.available = { { questID = id, title = title, repeatable = row and row.repeatable,
            frequency = row and row.frequency or 0 } }
        env.fire("GOSSIP_SHOW")
    end
    env.npc.selectAvailable = function()
        env.quest = { id = id, title = title, completable = (env.items[item] or 0) >= need }
        env.fire("QUEST_PROGRESS")
    end
    env.npc.complete = function()
        env.quest.choices = 0
        env.fire("QUEST_COMPLETE")
    end
    env.npc.reward = function()
        env.items[item] = env.items[item] - need
        env.handed = env.handed + 1
        show()
    end
    env.talk = show
end

local function lastLog(env)
    local log = env.AKForeverFastTurninDB.log
    return log[#log] or {}
end

scenario("Nuara Tremorhoof's \"More Unstable Magic\" (the user: \"akfast turnin isn't working for naura tremorhoof more unstable magic quest\"): five Motes of Unstable Magic a time are handed in for as long as they last, whatever the game says about the quest - and with fewer than five the quest is not opened", function()
    local MORE, MOTE = 98476, 274964
    local env = start({ items = { [MOTE] = 12 } })
    env.npcName = "Nuara Tremorhoof"
    collector(env, MORE, "More Unstable Magic", MOTE, 5) -- (the list calls it neither repeatable nor daily)
    env.talk()
    equal(env.handed, 2, "twice five")
    equal(env.items[MOTE], 2, "two left: not enough for a third")
    equal(table.concat(env.calls, ", "),
        "gossip.SelectAvailableQuest 98476, CompleteQuest, GetQuestReward 0, gossip.SelectAvailableQuest 98476, CompleteQuest, GetQuestReward 0",
        "exactly the clicks a person makes")
    equal(env.ns.Holding(MORE), false, "two motes are not five")

    -- the Alliance's, at Archmage Celindra
    env = start({ items = { [MOTE] = 5 } })
    collector(env, 96602, "More Unstable Magic", MOTE, 5)
    env.talk()
    equal(env.handed, 1)

    -- opened by hand with too few: the buttons are the player's, and the log says what is missing
    env = start({ items = { [MOTE] = 4 } })
    env.quest = { id = MORE, title = "More Unstable Magic" }
    env.fire("QUEST_DETAIL")
    equal(#env.calls, 0)
    equal(lastLog(env).text, "More Unstable Magic (98476): left alone - 5 x Mote of Unstable Magic are not in your bags")
end)

-- The other hand-ins of the same kind (the user, after the motes: "can you scour for more?"): a thing
-- brought to one NPC for reputation, again and again. { quest, its name, the item, its name, how many }
local HANDINS = {
    { 8466, "Feathers for Grazle", 21377, "Deadwood Headdress Feather", 5 },
    { 8467, "Feathers for Nafien", 21377, "Deadwood Headdress Feather", 5 },
    { 8469, "Beads for Salfa", 21383, "Winterfall Spirit Beads", 5 },
    { 86747, "Legashi Horns", 235256, "Severed Legashi Horn", 5 },
    { 96246, "Blackmaw Pouches", 273050, "Blackmaw Pouch", 5 },
    { 93459, "More Al'Aketh Ears", 258771, "Al'Aketh Cultist's Ear", 5 },
    { 5402, "Minion's Scourgestones", 12840, "Minion's Scourgestone", 20 },
    { 5408, "Minion's Scourgestones", 12840, "Minion's Scourgestone", 20 },
    { 5510, "Minion's Scourgestones", 12840, "Minion's Scourgestone", 20 },
    { 5403, "Invader's Scourgestones", 12841, "Invader's Scourgestone", 10 },
    { 5407, "Invader's Scourgestones", 12841, "Invader's Scourgestone", 10 },
    { 5509, "Invader's Scourgestones", 12841, "Invader's Scourgestone", 10 },
    { 5404, "Corruptor's Scourgestones", 12843, "Corruptor's Scourgestone", 1 },
    { 5406, "Corruptor's Scourgestones", 12843, "Corruptor's Scourgestone", 1 },
    { 5508, "Corruptor's Scourgestones", 12843, "Corruptor's Scourgestone", 1 },
    { 3803, "Morrowgrain to Darnassus", 11040, "Morrowgrain", 10 },
    { 3804, "Morrowgrain to Thunder Bluff", 11040, "Morrowgrain", 10 },
    { 1878, "Water Pouch Bounty", 8483, "Wastewander Water Pouch", 5 },
    { 2881, "Troll Necklace Bounty", 9259, "Troll Tribal Necklace", 5 },
    { 6701, "Syndicate Emblems", 17124, "Syndicate Emblem", 1 },
    -- (the user, 2026-12-03: "Add Twilight Texts")
    { 8319, "Encrypted Twilight Texts", 20404, "Encrypted Twilight Text", 10 },
}

scenario("the other reputation hand-ins of the same kind (the user: \"can you scour for more?\") - Timbermaw feathers and beads, Ekkal's horns and pouches, Al'Aketh ears, Scourgestones, Morrowgrain, water pouches, troll necklaces, Syndicate emblems, Twilight texts: each is handed in as often as its things last, whatever the game says about the quest, and not opened one short", function()
    for _, row in ipairs(HANDINS) do
        local id, title, item, thing, need = row[1], row[2], row[3], row[4], row[5]
        local what = title .. " (" .. id .. ")"

        -- twice what it asks, and one more: two hand-ins, one left over
        local env = start({ items = { [item] = 2 * need + (need > 1 and 1 or 0) } })
        collector(env, id, title, item, need) -- (the list calls it neither repeatable nor daily)
        env.talk()
        equal(env.handed, 2, what .. ": handed in twice")
        equal(env.ns.Holding(id), false, what .. ": what is left is not enough")

        -- one short: the list is left as it is
        env = start({ items = { [item] = need - 1 } })
        collector(env, id, title, item, need)
        env.talk()
        equal(env.handed, 0, what .. ": one short")
        equal(#env.calls, 0, what .. ": one short, nothing clicked")

        -- opened by hand one short: the log names the thing
        env.quest = { id = id, title = title }
        env.fire("QUEST_DETAIL")
        equal(#env.calls, 0)
        equal(lastLog(env).text, what .. ": left alone - " .. (need == 1 and (thing .. " is") or (need .. " x " .. thing .. " are"))
            .. " not in your bags")
    end

    -- two that are NOT on the list, on purpose: things that are also spent at a vendor
    local env = start({ items = { [263439] = 8, [254432] = 5 } })
    equal(env.ns.Holding(93925), nil, "Beads for Brerufa: Deadwood Tribal Beads also buy things")
    equal(env.ns.Wanted(93925), false)
    equal(env.ns.Wanted(92811), false, "Economic Warfare: Carved Centaur Totems also buy things, and it costs reputation")
    equal(env.ns.Wanted(92812), false)
    equal(env.ns.Wanted(8324), false, "Still Believing: the same texts at Hermit Ortell, for no reputation - only if the game calls it repeatable")
    equal(env.ns.Holding(8324), nil)
end)

scenario("a quest the game draws its blue mark for is repeatable (\"Feathers for Nafien\" was left alone as \"not repeatable\" in the user's log) - here one that is on no list, \"Still Believing\": a daily or weekly frequency on the list's row, the kind \"recurring\", or the open window's own word", function()
    local TEXTS, TEXT = 8324, 20404 -- (on no list, on purpose: see tools/gen_quests.py)
    -- the row's frequency, in the NPC's list
    for _, frequency in ipairs({ 1, 2, 3 }) do
        local env = start({ items = { [TEXT] = 10 } })
        collector(env, TEXTS, "Still Believing", TEXT, 10, { repeatable = false, frequency = frequency })
        env.talk()
        equal(env.handed, 1, "frequency " .. frequency)
    end
    -- the kind the game gives the quest (what Blizzard's own list goes by)
    local env = start({ items = { [TEXT] = 10 }, kinds = { [TEXTS] = 5 } })
    collector(env, TEXTS, "Still Believing", TEXT, 10)
    env.talk()
    equal(env.handed, 1, "the kind 'recurring'")
    -- the older greeting window's row
    env = start()
    env.greeting.available = {
        { questID = 7000, title = "A proper quest", frequency = 0 },
        { questID = TEXTS, title = "Still Believing", frequency = 1 },
    }
    env.fire("QUEST_GREETING")
    equal(table.concat(env.calls, ", "), "greeting.SelectAvailableQuest 2")
    -- an NPC with nothing else to offer opens the quest at once, without a list: the window's own word
    env = start()
    env.quest = { id = TEXTS, title = "Still Believing", completable = true, choices = 0, daily = true }
    env.fire("QUEST_PROGRESS"); env.fire("QUEST_COMPLETE")
    equal(table.concat(env.calls, ", "), "CompleteQuest, GetQuestReward 0")
    env = start()
    env.quest = { id = TEXTS, title = "Still Believing", completable = true, choices = 0, weekly = true }
    env.fire("QUEST_PROGRESS")
    equal(table.concat(env.calls, ", "), "CompleteQuest")

    -- none of it: an ordinary quest, left alone - and a client without these words loads and leaves it alone too
    env = start({ items = { [TEXT] = 10 } })
    collector(env, TEXTS, "Still Believing", TEXT, 10, { repeatable = false, frequency = 0 })
    env.talk()
    equal(#env.calls, 0)
    env = start({ without = { "C_QuestInfoSystem", "QuestIsDaily", "QuestIsWeekly" } })
    env.Enum.QuestFrequency, env.Enum.QuestClassification = nil, nil
    collector(env, TEXTS, "Still Believing", TEXT, 10)
    env.talk()
    env.quest = { id = TEXTS, title = "Still Believing", completable = true, choices = 0 }
    env.fire("QUEST_PROGRESS")
    equal(#env.calls, 0)
    -- ...where a frequency still counts by its number
    env = start({ items = { [TEXT] = 10 } })
    env.Enum.QuestFrequency = nil
    collector(env, TEXTS, "Still Believing", TEXT, 10, { frequency = 1 })
    env.talk()
    equal(env.handed, 1)
end)

scenario("a repeatable hand-in you do not have the things for is opened once, then stays in the list until your bags change - the NPC's other quests are not hidden behind its window", function()
    local TEXTS, TEXT = 8324, 20404 -- (on no list, on purpose: see tools/gen_quests.py)
    local env = start({ items = { [TEXT] = 8 } })
    collector(env, TEXTS, "Still Believing", TEXT, 10, { frequency = 1 })
    env.talk()
    equal(table.concat(env.calls, ", "), "gossip.SelectAvailableQuest 8324", "opened: only its window says what is missing")
    equal(lastLog(env).text, "Still Believing (8324): left alone - not everything it asks for is there")
    env.now = env.now + 60
    env.talk()
    equal(#env.calls, 1, "a minute later: not opened again")
    -- two more texts
    env.items[TEXT] = 10
    env.fire("BAG_UPDATE_DELAYED")
    env.now = env.now + 60
    env.talk()
    equal(env.handed, 1, "the bags changed: asked again, and handed in")
end)

scenario("what the game itself said about a quest that was left alone is kept next to the log line, for reading the saved file afterwards - and '/akft log' does not print it", function()
    local env = start({ kinds = { [7000] = 7 } })
    env.gossip.available = { { questID = 7000, title = "A proper quest", repeatable = false, frequency = 0 } }
    env.fire("GOSSIP_SHOW")
    equal(lastLog(env).text, "A proper quest (7000): left alone - not repeatable")
    equal(lastLog(env).facts, "list: repeatable=false frequency=0; kind=7 log=false")
    -- a quest window that opened without a list
    env = start()
    env.quest = { id = 7001, title = "Another proper quest", completable = true, choices = 0 }
    env.fire("QUEST_PROGRESS")
    equal(#env.calls, 0)
    equal(lastLog(env).text, "Another proper quest (7001): left alone - not repeatable")
    equal(lastLog(env).facts, "window: daily=false weekly=false; kind=7 log=false")
    env.slash("log")
    check(printed(env, "Another proper quest (7001): left alone - not repeatable"))
    check(not printed(env, "kind=7"), "the facts are for the saved file")
    -- what the game keeps secret is called that, and never looked into
    env = start({ secret = "hush" })
    env.gossip.available = { { questID = 7000, title = "A proper quest", repeatable = "hush", frequency = "hush" } }
    env.fire("GOSSIP_SHOW")
    equal(lastLog(env).facts, "list: repeatable=secret frequency=secret; kind=7 log=false")
end)

scenario("a quest ready to hand in goes before one to pick up, and one that is not finished is not opened", function()
    local env = start()
    env.gossip.active = {
        { questID = 7001, title = "Cloth for the cause", repeatable = true, isComplete = false },
        { questID = 7003, title = "Ore for the cause", repeatable = true, isComplete = true },
    }
    env.gossip.available = { { questID = 7004, title = "Herbs for the cause", repeatable = true } }
    env.fire("GOSSIP_SHOW")
    equal(table.concat(env.calls, ", "), "gossip.SelectActiveQuest 7003")
end)

scenario("a Craftsman's Writ: accepted when the writ is opened, handed in at the customer", function()
    local env = start()
    env.quest = { id = 94213, title = "Craftsman's Writ: Lesser Mana Potion" }
    env.fire("QUEST_DETAIL")
    equal(table.concat(env.calls, ", "), "AcceptQuest")
    env.quest = { id = 94213, title = "Craftsman's Writ: Lesser Mana Potion", completable = true, choices = 1 }
    env.fire("QUEST_PROGRESS"); env.fire("QUEST_COMPLETE")
    equal(table.concat(env.calls, ", "), "AcceptQuest, CompleteQuest, GetQuestReward 1", "one reward on offer is no choice")
    -- at the customer through his list
    env = start()
    env.gossip.active = { { questID = 94213, title = "Craftsman's Writ: Lesser Mana Potion", isComplete = true } }
    env.fire("GOSSIP_SHOW")
    equal(table.concat(env.calls, ", "), "gossip.SelectActiveQuest 94213")
end)

scenario("it stops where a person has to decide: a choice of rewards, gold to pay, things still missing", function()
    local env = start()
    env.quest = { id = 94213, title = "A writ", completable = true, choices = 2 }
    env.fire("QUEST_COMPLETE")
    equal(#env.calls, 0, "two rewards to choose from: yours to pick")
    env.quest = { id = 94213, title = "A writ", completable = true, choices = 0, money = 5000 }
    env.fire("QUEST_COMPLETE")
    equal(#env.calls, 0, "a hand-in that costs gold is never paid for you")
    env.quest = { id = 94213, title = "A writ", completable = false }
    env.fire("QUEST_PROGRESS")
    equal(#env.calls, 0, "not everything is there yet: the window stays as it is")
end)

scenario("a quest the game accepts by itself is acknowledged, not accepted twice", function()
    local env = start({ repeatable = { [7002] = true } })
    env.quest = { id = 7002, title = "More cloth", autoAccept = true }
    env.fire("QUEST_DETAIL")
    equal(table.concat(env.calls, ", "), "AcknowledgeAutoAcceptQuest")
end)

scenario("Shift held means hands off; '/akft off' the same until '/akft on' - and the switch is kept for next time", function()
    local env = start({ items = { [248765] = 1 } })
    dokimi(env)
    env.shift = true
    env.talk()
    equal(#env.calls, 0, "Shift held: nothing")
    env.shift = false
    env.slash("off")
    check(printed(env, "off"), "says so")
    env.talk()
    equal(#env.calls, 0, "switched off: nothing")
    equal(env.AKForeverFastTurninDB.enabled, false, "saved")

    local again = start({ items = { [248765] = 1 }, db = env.AKForeverFastTurninDB })
    dokimi(again)
    again.talk()
    equal(#again.calls, 0, "still off next session")
    again.slash("on")
    again.talk()
    equal(again.handed, 1, "and back on")
end)

scenario("the older greeting window is read the same way, by its row numbers", function()
    local env = start({ repeatable = { [7002] = true } })
    env.greeting.active = {
        { questID = 7000, title = "A proper quest", isComplete = true },
        { questID = 7002, title = "More cloth", isComplete = true },
    }
    env.greeting.available = { { questID = 7005, title = "Even more cloth", repeatable = true } }
    env.fire("QUEST_GREETING")
    equal(table.concat(env.calls, ", "), "greeting.SelectActiveQuest 2", "the repeatable one that is ready, by its row")

    env = start()
    env.greeting.available = {
        { questID = 7000, title = "A proper quest", repeatable = false },
        { questID = 91899, title = "A Sealed Crate", repeatable = false },
        { questID = 7005, title = "Even more cloth", repeatable = true },
    }
    env.fire("QUEST_GREETING")
    equal(table.concat(env.calls, ", "), "greeting.SelectAvailableQuest 3", "the row's own repeatable flag; a crate quest without its crate is skipped")
end)

scenario("a window that comes back without anything having happened is tried once, not again and again", function()
    local env = start()
    env.gossip.available = { { questID = 7001, title = "Cloth for the cause", repeatable = true } }
    env.fire("GOSSIP_SHOW")
    env.fire("GOSSIP_SHOW"); env.fire("GOSSIP_SHOW") -- the game did not move on
    equal(count(env, "gossip.SelectAvailableQuest"), 1, "one try")
    env.now = env.now + 10
    env.fire("GOSSIP_SHOW")
    equal(count(env, "gossip.SelectAvailableQuest"), 2, "a while later (you talked to the NPC again) it is tried afresh")
end)

scenario("a client without these calls, or one that answers in secrets: quietly nothing", function()
    local secret = 94213 -- (a writ's quest number: used unguarded, it WOULD be clicked through)
    local env = start({ secret = secret, without = { "C_QuestLog", "C_Item" } })
    env.gossip.available = { { questID = secret, title = "?", repeatable = true }, { questID = 7000, title = "A proper quest" } }
    env.gossip.active = { { questID = 91899, title = "A Sealed Crate", isComplete = secret } }
    env.fire("GOSSIP_SHOW")
    env.quest = { id = secret, title = "?", completable = true }
    env.fire("QUEST_DETAIL"); env.fire("QUEST_PROGRESS"); env.fire("QUEST_COMPLETE")
    equal(#env.calls, 0)
    equal(env.ns.Holding(91899), false, "no item call on this client: a crate cannot be seen, so its quest is not picked up")

    env = start({ without = { "C_GossipInfo", "GetQuestID", "GetNumActiveQuests", "IsShiftKeyDown" } })
    env.fire("GOSSIP_SHOW"); env.fire("QUEST_GREETING"); env.fire("QUEST_DETAIL"); env.fire("QUEST_PROGRESS"); env.fire("QUEST_COMPLETE")
    equal(#env.calls, 0)
end)

scenario("'/akft' says what it is doing; '/akft log' lists what it did and what it left alone, and why", function()
    local env = start({ items = { [248765] = 1 } })
    env.slash("")
    check(printed(env, "on"), "its state")
    check(printed(env, "Shift"), "and how to hold it off")
    dokimi(env)
    env.gossip.available = { { questID = 7000, title = "A proper quest" } }
    env.fire("GOSSIP_SHOW")
    env.talk()
    env.slash("log")
    check(printed(env, "A proper quest (7000): left alone - not repeatable"), table.concat(env.printed, " | "))
    check(printed(env, "A Sealed Crate (91899): picked up"), "what it did")
    check(printed(env, "A Sealed Crate (91899): handed in"), "to the end")
    check(#env.AKForeverFastTurninDB.log <= 40, "the saved log is short")

    -- the log is saved, so it can be read after the session
    local again = start({ db = env.AKForeverFastTurninDB })
    again.slash("log")
    check(printed(again, "A Sealed Crate (91899): handed in"), "there next session")
    for n = 1, 100 do
        again.ns.Log("line " .. n)
    end
    again.ns.Log("line 100"); again.ns.Log("line 95")
    equal(#again.AKForeverFastTurninDB.log, 40, "and never grows past forty lines - nor repeats what it has just said")
    equal(again.AKForeverFastTurninDB.log[40].text, "line 100")
end)

-- An escort NPC, as far as this addon can tell: a list with the quest on offer, and its offer window.
local function escortNPC(env, id, title, extra)
    local row = { questID = id, title = title, repeatable = false }
    for key, value in pairs(extra or {}) do
        row[key] = value
    end
    env.quest = nil
    env.gossip.active, env.gossip.available = {}, { row }
    env.npc.selectAvailable = function(picked)
        env.quest = { id = picked, title = title }
        env.fire("QUEST_DETAIL")
    end
    env.now = env.now + 10
    env.fire("GOSSIP_SHOW")
end

scenario("an escort is started for you: picked from the NPC's list and accepted - and handed in by you, not by the addon", function()
    local env = start()
    escortNPC(env, 219, "Missing In Action")
    equal(count(env, "gossip.SelectAvailableQuest 219"), 1)
    equal(count(env, "AcceptQuest"), 1)
    check(env.AKForeverFastTurninDB.log[1].text:find("Missing In Action (219): started - an escort", 1, true), env.AKForeverFastTurninDB.log[1].text)

    -- an NPC whose first window is the offer itself
    env.now = env.now + 10
    env.quest = { id = 435, title = "Escorting Erland" }
    env.fire("QUEST_DETAIL")
    equal(count(env, "AcceptQuest"), 2)

    -- the older greeting window
    env.now = env.now + 10
    env.greeting.available = { { questID = 863, title = "The Escape", repeatable = false } }
    env.fire("QUEST_GREETING")
    equal(count(env, "greeting.SelectAvailableQuest 1"), 1)

    -- the hand-in is yours: not opened from the list, not continued, not completed
    env.now = env.now + 10
    env.gossip.active, env.gossip.available = { { questID = 219, title = "Missing In Action", isComplete = true } }, {}
    env.fire("GOSSIP_SHOW")
    equal(count(env, "gossip.SelectActiveQuest"), 0)
    env.quest = { id = 219, title = "Missing In Action", completable = true }
    env.fire("QUEST_PROGRESS")
    env.fire("QUEST_COMPLETE")
    equal(count(env, "CompleteQuest"), 0)
    equal(count(env, "GetQuestReward"), 0)

    -- a quest that is no escort and not repeatable is still nobody's business
    escortNPC(env, 783, "A Threat Within")
    equal(count(env, "gossip.SelectAvailableQuest 783"), 0)
    -- ... nor is the long event in Blackrock Depths, which is left off the list on purpose
    escortNPC(env, 4322, "Jail Break!")
    equal(count(env, "gossip.SelectAvailableQuest 4322"), 0)
    check(env.ns.Quests.escorts[219] and env.ns.Quests.escorts[1144] and not env.ns.Quests.escorts[4322] and not env.ns.Quests.escorts[3525])
end)

scenario("the escort inside Razorfen Downs is never started and never joined: in the list, at its offer, when the game calls it repeatable, when someone in the party starts it", function()
    local env = start({ repeatable = { [3525] = true } })
    escortNPC(env, 3525, "Extinguishing the Idol", { repeatable = true })
    equal(count(env, "gossip.SelectAvailableQuest"), 0)
    check(env.AKForeverFastTurninDB.log[1].text:find("never started for you", 1, true), env.AKForeverFastTurninDB.log[1].text)
    env.quest = { id = 3525, title = "Extinguishing the Idol" }
    env.fire("QUEST_DETAIL")
    equal(count(env, "AcceptQuest"), 0)
    env.fire("QUEST_ACCEPT_CONFIRM", "Purr Rogie", "Extinguishing the Idol", 3525)
    env.fire("QUEST_ACCEPT_CONFIRM", "Purr Rogie", "Extinguishing the Idol") -- a client that does not give the number
    equal(count(env, "ConfirmAcceptQuest"), 0)
    equal(count(env, "StaticPopup_Hide"), 0)
    -- its hand-in is left alone as well
    env.gossip.active, env.gossip.available = { { questID = 3525, title = "Extinguishing the Idol", isComplete = true, repeatable = true } }, {}
    env.fire("GOSSIP_SHOW")
    equal(count(env, "gossip.SelectActiveQuest"), 0)
    env.slash("log")
    check(printed(env, "Extinguishing the Idol (3525): left alone - this one is never started for you"), table.concat(env.printed, " | "))
end)

scenario("Grark Lorkrub is left alone (the user: \"fast turn in needs to NOT work on grark larkrub - that is a two step turn in and everyone needs to wait\"): his hand-in is yours, and \"Precarious Predicament\", which sets him walking the moment one of the party accepts it, is never started and never joined", function()
    -- step one: the hand-in of "Grark Lorkrub" - not made, even if the game were to call it repeatable
    local env = start({ repeatable = { [4122] = true } })
    env.gossip.active, env.gossip.available = { { questID = 4122, title = "Grark Lorkrub", isComplete = true, repeatable = true } }, {}
    env.fire("GOSSIP_SHOW")
    equal(count(env, "gossip.SelectActiveQuest"), 0)
    env.quest = { id = 4122, title = "Grark Lorkrub", completable = true, choices = 0, daily = true }
    env.fire("QUEST_PROGRESS")
    env.fire("QUEST_COMPLETE")
    equal(count(env, "CompleteQuest"), 0)
    equal(count(env, "GetQuestReward"), 0)

    -- step two: the escort he offers next - not picked from his list, not accepted at its offer
    env = start()
    escortNPC(env, 4121, "Precarious Predicament")
    equal(count(env, "gossip.SelectAvailableQuest"), 0)
    env.now = env.now + 10
    env.greeting.available = { { questID = 4121, title = "Precarious Predicament", repeatable = false } }
    env.fire("QUEST_GREETING")
    equal(count(env, "greeting.SelectAvailableQuest"), 0)
    env.quest = { id = 4121, title = "Precarious Predicament" }
    env.fire("QUEST_DETAIL") -- (the window the game opens by itself after the hand-in)
    equal(count(env, "AcceptQuest"), 0)
    -- ... and not joined when someone else starts it: the question stays on the screen
    env.fire("QUEST_ACCEPT_CONFIRM", "Purr Rogie", "Precarious Predicament", 4121)
    env.fire("QUEST_ACCEPT_CONFIRM", "Purr Rogie", "Precarious Predicament") -- a client that does not give the number
    equal(count(env, "ConfirmAcceptQuest"), 0)
    equal(count(env, "StaticPopup_Hide"), 0)
    check(not env.ns.Quests.escorts[4121] and env.ns.Quests.never[4121] and env.ns.Quests.never[4122])
    env.slash("log")
    check(printed(env, "Precarious Predicament (4121): left alone - this one is never started for you"), table.concat(env.printed, " | "))
end)

scenario("someone in the party starts an escort: you join without a click and the game's question goes away", function()
    local env = start()
    env.fire("QUEST_ACCEPT_CONFIRM", "Purr Rogie", "Missing In Action", 219)
    equal(count(env, "ConfirmAcceptQuest"), 1)
    equal(count(env, "StaticPopup_Hide QUEST_ACCEPT"), 1)
    check(env.AKForeverFastTurninDB.log[1].text:find("Missing In Action (219): joined - Purr Rogie started it", 1, true), env.AKForeverFastTurninDB.log[1].text)

    -- any quest the game asks this about, on the escort list or not; the number missing, the name does
    env.now = env.now + 10
    env.fire("QUEST_ACCEPT_CONFIRM", "Purr Rogie", "Jail Break!", 4322)
    env.now = env.now + 10
    env.fire("QUEST_ACCEPT_CONFIRM", "Purr Rogie", "The Attack!")
    equal(count(env, "ConfirmAcceptQuest"), 3)

    -- the same question twice in a moment is answered once
    env.fire("QUEST_ACCEPT_CONFIRM", "Purr Rogie", "The Attack!")
    equal(count(env, "ConfirmAcceptQuest"), 3)

    -- Shift held: yours to answer
    env.now = env.now + 10
    env.shift = true
    env.fire("QUEST_ACCEPT_CONFIRM", "Purr Rogie", "Missing In Action", 219)
    equal(count(env, "ConfirmAcceptQuest"), 3)
    env.shift = false

    -- a client without the dialog call: joined all the same
    local bare = start({ without = { "StaticPopup_Hide" } })
    bare.fire("QUEST_ACCEPT_CONFIRM", "Purr Rogie", "Missing In Action", 219)
    equal(count(bare, "ConfirmAcceptQuest"), 1)

    -- which quest it is kept secret: it could be the one that is never joined, so nothing is answered
    local SECRET = {}
    local hidden = start({ secret = SECRET })
    hidden.fire("QUEST_ACCEPT_CONFIRM", SECRET, SECRET, SECRET)
    equal(count(hidden, "ConfirmAcceptQuest"), 0)
    hidden.fire("QUEST_ACCEPT_CONFIRM", SECRET, "Missing In Action", SECRET) -- the name alone is enough to know
    equal(count(hidden, "ConfirmAcceptQuest"), 1)
end)

scenario("'/akft escorts off' leaves every escort to you, starting and joining, and is kept for next time; the hand-ins go on", function()
    local env = start({ items = { [248765] = 1 } })
    env.slash("escorts off")
    check(printed(env, "escorts: off"), table.concat(env.printed, " | "))
    escortNPC(env, 219, "Missing In Action")
    equal(count(env, "gossip.SelectAvailableQuest"), 0)
    env.quest = { id = 219, title = "Missing In Action" }
    env.fire("QUEST_DETAIL")
    equal(count(env, "AcceptQuest"), 0)
    env.fire("QUEST_ACCEPT_CONFIRM", "Purr Rogie", "Missing In Action", 219)
    equal(count(env, "ConfirmAcceptQuest"), 0)
    -- a sealed crate still goes
    dokimi(env)
    env.talk()
    equal(env.handed, 1)

    local again = start({ db = env.AKForeverFastTurninDB })
    escortNPC(again, 219, "Missing In Action")
    equal(count(again, "gossip.SelectAvailableQuest"), 0)
    again.slash("escorts on")
    check(printed(again, "escorts: on"))
    escortNPC(again, 219, "Missing In Action")
    equal(count(again, "gossip.SelectAvailableQuest 219"), 1)
    again.slash("")
    check(printed(again, "/akft escorts"), "the status names the switch")
end)

-- An NPC who talks. pages = { { options = { line(...) }, active = {...}, available = {...} }, ... }: a line
-- that is said leads to the page it names (line's "to"); env.talk(page) opens a page (the first by default).
local TALK = 132053 -- the speech bubble of plain talk (Interface\GossipFrame\GossipGossipIcon)

local function line(name, to, fields)
    local option = { name = name, icon = TALK, status = 0, flags = 0, orderIndex = 0, rewards = {},
        selectOptionWhenOnlyOption = false, to = to }
    for key, value in pairs(fields or {}) do
        option[key] = value
    end
    return option
end

local function talker(env, pages)
    local function show(page)
        env.page, env.quest = page, nil
        env.gossip.active, env.gossip.available = pages[page].active or {}, pages[page].available or {}
        env.gossip.options = pages[page].options or {}
        env.fire("GOSSIP_SHOW")
    end
    -- a line with confirm = { text, cost }: the game asks "are you sure" first (GOSSIP_CONFIRM) and moves
    -- on only when that is answered with SelectOption(id, "", true)
    env.npc.say = function(index)
        for _, option in ipairs(env.gossip.options) do
            if (option.orderIndex or 0) == index then
                if option.confirm then
                    env.fire("GOSSIP_CONFIRM", option.gossipOptionID, option.confirm.text, option.confirm.cost or 0)
                elseif option.to then
                    show(option.to)
                end
                return
            end
        end
    end
    env.npc.confirm = function(id, confirmed)
        for _, option in ipairs(env.gossip.options) do
            if option.gossipOptionID == id and option.confirm and confirmed == true then
                env.confirmed = (env.confirmed or 0) + 1
                if option.to then
                    show(option.to)
                end
                return
            end
        end
    end
    env.talk = function(page) show(page or 1) end
end

-- one page with these things on it, talked to once: how many lines were said
local function said(page, opts)
    local env = start(opts)
    talker(env, { page })
    env.talk()
    return count(env, "gossip.SelectOptionByIndex"), env
end

local function logged(env, text)
    for _, entry in ipairs(env.AKForeverFastTurninDB.log) do
        if entry.text:find(text, 1, true) then
            return true
        end
    end
    return false
end

scenario("an NPC with one thing to say - Velarok's story - is talked through page by page, and the page with nothing left to say stays open", function()
    local env = start()
    talker(env, {
        -- (the quest that wants the story heard is on his page, unfinished: nothing to do with it yet)
        { active = { { questID = 3441, title = "Divine Retribution", isComplete = false } },
          options = { line("Tell me what drives this vengeance?", 2, { gossipOptionID = 501 }) } },
        { options = { line("Continue please.", 3, { gossipOptionID = 502 }) } },
        { options = { line("Let me confer with my colleagues.", 4, { gossipOptionID = 503, orderIndex = 2 }) } },
        { options = {} },
    })
    env.talk()
    equal(table.concat(env.calls, ", "),
        "gossip.SelectOptionByIndex 0, gossip.SelectOptionByIndex 0, gossip.SelectOptionByIndex 2",
        "the call of the line's own button, with the line's place on its page")
    equal(env.page, 4, "the last page is open")
    env.slash("log")
    check(printed(env, 'Velarok Windblade: said "Tell me what drives this vengeance?"'), table.concat(env.printed, " | "))
    check(printed(env, 'Velarok Windblade: said "Let me confer with my colleagues."'))
end)

scenario("the one line is said only where nothing else is to be done: not next to a second line, a quest to pick up or one ready to hand in", function()
    equal(said({ options = { line("Tell me more.") } }), 1, "one plain line")
    equal(said({ options = { line("Tell me more.", nil, { flags = 1 }) } }), 1, "a line the game marks (Quest)")
    equal(said({ options = { line("Tell me more."), line("Goodbye.", nil, { orderIndex = 1 }) } }), 0, "two lines: yours to choose")
    equal(said({ options = {} }), 0, "nothing to say")
    equal(said({ options = { line("Tell me more.") },
        available = { { questID = 7001, title = "A New Errand", repeatable = false } } }), 0, "a quest to pick up comes first, and is yours")
    equal(said({ options = { line("Tell me more.") },
        active = { { questID = 7002, title = "An Old Errand", isComplete = true } } }), 0, "a quest ready to hand in comes first, and is yours")

    -- a repeatable quest next to the line: the quest is opened, the line is not said
    local n, env = said({ options = { line("Tell me more.") },
        available = { { questID = 7003, title = "More Pelts", repeatable = true } } })
    equal(n, 0)
    equal(count(env, "gossip.SelectAvailableQuest 7003"), 1)
    -- ...and opening it was this page's click, whatever the page's list says a moment later
    env = start()
    talker(env, { { options = { line("Tell me more.") },
        available = { { questID = 7003, title = "More Pelts", repeatable = true } } } })
    env.npc.selectAvailable = function() table.remove(env.gossip.available) end
    env.talk()
    equal(count(env, "gossip.SelectAvailableQuest 7003"), 1)
    equal(count(env, "gossip.SelectOptionByIndex"), 0, "one click a page")

    -- a list the game does not let it read: whether a quest waits there is not known
    local SECRET = {}
    n, env = said({ options = { line("Tell me more.") }, available = SECRET }, { secret = SECRET })
    equal(n, 0, "the list of quests is kept secret")
end)

scenario("only plain talk that is free to say: a banker's, trainer's or flight master's line, one that casts a spell or plays a movie, a locked one and one the game picks itself are left alone - and the log says why", function()
    local n, env = said({ options = { line("I would like to check my deposit box.", nil, { icon = 132050 }) } })
    equal(n, 0, "a banker's line")
    check(logged(env, 'Velarok Windblade: "I would like to check my deposit box." left alone - not plain talk (icon 132050)'),
        env.AKForeverFastTurninDB.log[1] and env.AKForeverFastTurninDB.log[1].text)
    n = said({ options = { line("I need a ride.", nil, { icon = 132057 }) } })
    equal(n, 0, "a flight master's line")
    n = said({ options = { line("Train me.", nil, { icon = 132058 }) } })
    equal(n, 0, "a trainer's line")
    n, env = said({ options = { line("Show me.", nil, { overrideIconID = 4000001 }) } })
    equal(n, 0, "a line with a picture of its own")
    check(logged(env, "not plain talk (icon 4000001)"))
    n, env = said({ options = { line("Send me there.", nil, { spellID = 12345 }) } })
    equal(n, 0, "a line that casts a spell")
    check(logged(env, '"Send me there." left alone - it casts a spell'))
    n, env = said({ options = { line("Show me what happened.", nil, { flags = 2 }) } })
    equal(n, 0, "a line that plays a movie")
    check(logged(env, "left alone - it plays a movie"))
    n, env = said({ options = { line("Let me in.", nil, { status = 2 }) } })
    equal(n, 0, "a locked line")
    check(logged(env, "left alone - it cannot be said right now"))
    n, env = said({ options = { line("Open the bank.", nil, { selectOptionWhenOnlyOption = true }) } })
    equal(n, 0, "a line the game picks by itself")
    equal(#env.AKForeverFastTurninDB.log, 0, "nothing to say about that one")
end)

scenario("inside a dungeon or raid the one line is yours - there it can start a fight; where the game does not say which it is, the same", function()
    local env = start()
    talker(env, { { options = { line("That's it! I'm tired of helping you out.") } } })
    env.npcName = "Sergeant Bly"
    env.instance = true
    env.talk()
    equal(count(env, "gossip.SelectOptionByIndex"), 0)
    check(logged(env, 'Sergeant Bly: "That\'s it! I\'m tired of helping you out." left alone - inside a dungeon or raid one line can start a fight'),
        env.AKForeverFastTurninDB.log[1] and env.AKForeverFastTurninDB.log[1].text)
    env.instance = false
    env.talk()
    equal(count(env, "gossip.SelectOptionByIndex"), 1, "outside it is said")

    local n = said({ options = { line("Tell me more.") } }, { without = { "IsInInstance" } })
    equal(n, 0, "a client that cannot say where you are")
    local SECRET = {}
    local hidden = start({ secret = SECRET })
    hidden.IsInInstance = function() return SECRET end
    talker(hidden, { { options = { line("Tell me more.") } } })
    hidden.talk()
    equal(count(hidden, "gossip.SelectOptionByIndex"), 0, "a secret answer")
end)

scenario("lines that lead round in a circle are each said once, and the same page sent twice gets one answer", function()
    local env = start()
    talker(env, {
        { options = { line("Tell me about the war.", 2, { gossipOptionID = 601 }) } },
        { options = { line("I see. What else?", 1, { gossipOptionID = 602 }) } },
    })
    env.talk()
    equal(count(env, "gossip.SelectOptionByIndex"), 2, "there and back, and no further")
    equal(env.page, 1)
    env.fire("GOSSIP_SHOW")
    equal(count(env, "gossip.SelectOptionByIndex"), 2, "the page again within a moment")
    env.now = env.now + 10
    env.talk()
    equal(count(env, "gossip.SelectOptionByIndex"), 4, "talking to him again later says them again")

    -- lines the game gives no number: told apart by their words
    local plainer = start()
    talker(plainer, {
        { options = { line("Tell me about the war.", 2) } },
        { options = { line("I see. What else?", 1) } },
    })
    plainer.talk()
    equal(count(plainer, "gossip.SelectOptionByIndex"), 2)
end)

scenario("Shift, '/akft off' and '/akft talk off' leave the line to you; the talk switch is kept for next time and the hand-ins go on", function()
    local page = { options = { line("Tell me more.") } }
    local env = start({ items = { [248765] = 1 } })
    talker(env, { page })
    env.shift = true
    env.talk()
    equal(count(env, "gossip.SelectOptionByIndex"), 0, "Shift held")
    env.shift = false
    env.slash("off")
    env.talk()
    equal(count(env, "gossip.SelectOptionByIndex"), 0, "/akft off")
    env.slash("on")
    check(printed(env, "talk: on"), "the status names the switch: " .. table.concat(env.printed, " | "))
    check(printed(env, "/akft talk off"))
    env.slash("talk off")
    check(printed(env, "talk: off"), table.concat(env.printed, " | "))
    env.talk()
    equal(count(env, "gossip.SelectOptionByIndex"), 0, "/akft talk off")
    equal(#env.AKForeverFastTurninDB.log, 0, "and nothing is said about lines while it is off")
    dokimi(env)
    env.talk()
    equal(env.handed, 1, "a sealed crate still goes")

    local again = start({ db = env.AKForeverFastTurninDB })
    talker(again, { page })
    again.talk()
    equal(count(again, "gossip.SelectOptionByIndex"), 0, "kept between sessions")
    again.slash("talk on")
    check(printed(again, "talk: on"))
    again.talk()
    equal(count(again, "gossip.SelectOptionByIndex"), 1)
end)

scenario("a client that tells less about its lines: quietly nothing, or the line said by what is known", function()
    -- no list of lines at all
    local env = start()
    talker(env, { { options = { line("Tell me more.") } } })
    env.C_GossipInfo.GetOptions = nil
    env.talk()
    equal(count(env, "gossip.SelectOptionByIndex"), 0)
    env.C_GossipInfo.GetOptions = function() return "?" end
    env.talk()
    equal(count(env, "gossip.SelectOptionByIndex"), 0)
    env.C_GossipInfo.GetOptions = function() return { 7 } end
    env.talk()
    equal(count(env, "gossip.SelectOptionByIndex"), 0)
    equal(table.concat(env.errors, " | "), "", "and no Lua error over a list that is not one")

    -- no way to say a line
    local mute = start()
    talker(mute, { { options = { line("Tell me more.") } } })
    mute.C_GossipInfo.SelectOptionByIndex = nil
    mute.talk()
    equal(#mute.AKForeverFastTurninDB.log, 0, "nothing is claimed that was not done")

    -- a line without a place, an NPC without a name, a client without the enums
    local bare = start({ without = { "Enum", "UnitName" } })
    talker(bare, { { options = { { name = "Tell me more.", icon = TALK, status = 0, flags = 0 } } } })
    bare.talk()
    equal(count(bare, "gossip.SelectOptionByIndex 0"), 1, "the first place, as Blizzard's button has it")
    check(logged(bare, 'The NPC: said "Tell me more."'), bare.AKForeverFastTurninDB.log[1] and bare.AKForeverFastTurninDB.log[1].text)

    -- secrets: the picture, the words, the list itself
    local SECRET = {}
    for _, fields in ipairs({ { icon = SECRET }, { name = SECRET }, { status = SECRET }, { flags = SECRET },
        { spellID = SECRET }, { orderIndex = SECRET }, { selectOptionWhenOnlyOption = SECRET }, { overrideIconID = SECRET } }) do
        local n = said({ options = { line("Tell me more.", nil, fields) } }, { secret = SECRET })
        equal(n, 0, "a secret " .. next(fields))
    end
    local LIST = { line("Tell me more.") } -- (it reads like a list of one line - and is not to be read)
    local hidden = start({ secret = LIST })
    talker(hidden, { { options = LIST } })
    hidden.talk()
    equal(count(hidden, "gossip.SelectOptionByIndex"), 0, "a secret list of lines")
end)

local SURE = "Are you sure you wish to challenge Kurvelk Shadowhoof?"

-- Kurvelk: one line, and the game wants it confirmed (confirm = false in fields: it does not ask)
local function kurvelk(env, fields, cost)
    env.npcName = "Kurvelk Shadowhoof"
    local option = line("I am ready.", 2, { gossipOptionID = 801, confirm = { text = SURE, cost = cost } })
    for key, value in pairs(fields or {}) do
        option[key] = value
    end
    talker(env, { { options = { option } }, { options = {} } })
end

local function offered(env)
    return env.button ~= nil and env.button.shown == true
end

scenario("a line it said that the game wants confirmed - Kurvelk Shadowhoof's \"Are you sure you wish...\" - is confirmed too, and Blizzard's dialog put away", function()
    local env = start()
    kurvelk(env)
    env.talk()
    equal(table.concat(env.calls, ", "), "gossip.SelectOptionByIndex 0, gossip.SelectOption 801  true, StaticPopup_Hide GOSSIP_CONFIRM",
        "the line, then what the dialog's Accept button calls, then the dialog goes")
    equal(env.confirmed, 1); equal(env.page, 2)
    check(logged(env, 'Kurvelk Shadowhoof: said "I am ready."'))
    check(logged(env, 'Kurvelk Shadowhoof: confirmed "' .. SURE .. '"'), env.AKForeverFastTurninDB.log[2] and env.AKForeverFastTurninDB.log[2].text)
    check(not offered(env), "nothing to offer: it is done")
    -- Blizzard's own handler may show its dialog after ours ran: it is put away once more a moment later
    env.runTimers()
    equal(count(env, "StaticPopup_Hide GOSSIP_CONFIRM"), 2)
    -- the same question sent again is not answered again
    env.fire("GOSSIP_CONFIRM", 801, SURE, 0)
    equal(count(env, "gossip.SelectOption"), 1)

    -- a client without timers or without the dialog call: confirmed all the same
    local bare = start({ without = { "C_Timer", "StaticPopup_Hide" } })
    kurvelk(bare)
    bare.talk()
    equal(bare.confirmed, 1)
end)

scenario("only its own line, and only for free: a line you clicked keeps its dialog, as does one that costs gold, another line's question, a late one, Shift held and talk off", function()
    -- you clicked the line yourself (nothing was said for you): the dialog is yours
    local env = start()
    kurvelk(env)
    env.fire("GOSSIP_CONFIRM", 801, SURE, 0)
    equal(count(env, "gossip.SelectOption"), 0, "no line of its own")
    equal(count(env, "StaticPopup_Hide"), 0)

    -- it costs gold
    env = start()
    kurvelk(env, nil, 500)
    env.talk()
    equal(count(env, "gossip.SelectOption"), 0, "gold to pay")
    equal(count(env, "StaticPopup_Hide"), 0, "the dialog stays for you")
    check(not offered(env), "and no 'from now on' for something that costs")
    check(logged(env, 'Kurvelk Shadowhoof: "' .. SURE .. '" left alone - it costs gold'), env.AKForeverFastTurninDB.log[2] and env.AKForeverFastTurninDB.log[2].text)
    env.fire("GOSSIP_CONFIRM", 801, SURE, 0)
    equal(count(env, "gossip.SelectOption"), 0, "and a second, free question is not taken for its line's either")

    -- a question about another line, one that comes late, one with nothing readable
    local SECRET = {}
    for _, case in ipairs({ { 802, 0, 0, "another line" }, { 801, 0, 10, "late" }, { SECRET, 0, 0, "a secret line" }, { 801, SECRET, 0, "a secret price" },
        { 801, false, 0, "no price" } }) do
        env = start({ secret = SECRET })
        kurvelk(env, { confirm = false })
        env.talk()
        equal(count(env, "gossip.SelectOptionByIndex"), 1, case[4])
        env.now = env.now + case[3]
        env.fire("GOSSIP_CONFIRM", case[1], SURE, case[2])
        equal(count(env, "gossip.SelectOption"), 0, case[4])
    end

    -- Shift held when the question comes; talk switched off; the whole addon off
    env = start()
    kurvelk(env, { confirm = false })
    env.talk()
    env.shift = true
    env.fire("GOSSIP_CONFIRM", 801, SURE, 0)
    equal(count(env, "gossip.SelectOption"), 0, "Shift")
    check(not offered(env), "hands off means no button either")
    env.shift = false
    env.slash("talk off")
    env.fire("GOSSIP_CONFIRM", 801, SURE, 0)
    equal(count(env, "gossip.SelectOption"), 0, "talk off")
    check(not offered(env))
    env.slash("talk on")
    env.slash("off")
    env.fire("GOSSIP_CONFIRM", 801, SURE, 0)
    equal(count(env, "gossip.SelectOption"), 0, "off")
    env.slash("on")
    env.fire("GOSSIP_CONFIRM", 801, SURE, 0)
    equal(count(env, "gossip.SelectOption"), 1, "and with all that out of the way, within the moment: confirmed")

    -- a line the game gives no number cannot be matched to a question; a client that cannot confirm
    env = start()
    kurvelk(env, { gossipOptionID = false, confirm = false })
    env.talk()
    env.fire("GOSSIP_CONFIRM", 801, SURE, 0)
    equal(count(env, "gossip.SelectOption"), 0, "a line without a number")
    env = start()
    kurvelk(env, { confirm = false })
    env.C_GossipInfo.SelectOption = nil
    env.talk()
    env.fire("GOSSIP_CONFIRM", 801, SURE, 0)
    equal(#env.AKForeverFastTurninDB.log, 1, "nothing is claimed that was not done")
    check(not offered(env), "and nothing offered that could not be done")
end)

scenario("a question it leaves to you gets a button of its own under the dialog, \"Accept from now on\" (the user: \"maybe add an auto accept from now on option for those\") - pressed, that question is accepted now and every time after, whoever clicked the line", function()
    local env = start()
    env.npcName = "Kurvelk Shadowhoof"
    env.popupShown = true
    env.fire("GOSSIP_CONFIRM", 801, SURE, 0) -- you clicked a line yourself
    equal(count(env, "gossip.SelectOption"), 0)
    check(offered(env), "the button is offered")
    equal(env.button.text, "Accept from now on")
    env.button.scripts.OnUpdate(env.button)
    equal(env.button.anchor, env.popup, "it hangs under Blizzard's dialog")
    check(offered(env))

    env.button.scripts.OnClick(env.button)
    equal(table.concat(env.calls, ", "), "gossip.SelectOption 801  true, StaticPopup_Hide GOSSIP_CONFIRM")
    check(not offered(env), "pressed: gone")
    equal(env.AKForeverFastTurninDB.always[801].who, "Kurvelk Shadowhoof")
    equal(env.AKForeverFastTurninDB.always[801].text, SURE)
    check(printed(env, '"' .. SURE .. '" is accepted for you from now on'), table.concat(env.printed, " | "))
    check(printed(env, "/akft always"))
    check(logged(env, 'Kurvelk Shadowhoof: confirmed "' .. SURE .. '" - and from now on'))

    -- the next time: accepted at once, nothing offered
    env.now = env.now + 60
    env.fire("GOSSIP_CONFIRM", 801, SURE, 0)
    equal(count(env, "gossip.SelectOption 801  true"), 2)
    equal(count(env, "StaticPopup_Hide GOSSIP_CONFIRM"), 2)
    check(not offered(env))
    check(logged(env, 'Kurvelk Shadowhoof: confirmed "' .. SURE .. '" - as you chose, from now on'))
    -- another question is still yours
    env.fire("GOSSIP_CONFIRM", 802, "Are you sure you wish to leave?", 0)
    equal(count(env, "gossip.SelectOption"), 2)
    check(offered(env))

    -- kept for the next session; never once it costs gold, never with Shift held, not with talk off
    local again = start({ db = env.AKForeverFastTurninDB })
    again.fire("GOSSIP_CONFIRM", 801, SURE, 0)
    equal(count(again, "gossip.SelectOption 801  true"), 1, "kept")
    again.now = again.now + 60
    again.fire("GOSSIP_CONFIRM", 801, SURE, 100)
    again.shift = true
    again.fire("GOSSIP_CONFIRM", 801, SURE, 0)
    again.shift = false
    again.slash("talk off")
    again.fire("GOSSIP_CONFIRM", 801, SURE, 0)
    again.slash("talk on")
    equal(count(again, "gossip.SelectOption"), 1, "gold, Shift, talk off: yours")

    -- '/akft always' lists them, '/akft always clear' forgets them
    again.printed = {}
    again.slash("always")
    check(printed(again, 'Kurvelk Shadowhoof: "' .. SURE .. '"'), table.concat(again.printed, " | "))
    again.slash("always clear")
    check(printed(again, "forgotten"), table.concat(again.printed, " | "))
    equal(next(again.AKForeverFastTurninDB.always), nil)
    again.now = again.now + 60
    again.fire("GOSSIP_CONFIRM", 801, SURE, 0)
    equal(count(again, "gossip.SelectOption"), 1, "forgotten: asked again")
    check(offered(again))
    again.printed = {}
    again.slash("always")
    check(printed(again, "no question is accepted for you yet"), table.concat(again.printed, " | "))
    again.slash("")
    check(printed(again, "/akft always"), "the status names the command")
end)

scenario("the button goes when the dialog goes - cancelled, the NPC's window closed, a new page, the dialog gone from the screen - and one press is one answer", function()
    for _, how in ipairs({ "GOSSIP_CONFIRM_CANCEL", "GOSSIP_CLOSED", "GOSSIP_SHOW", "gone" }) do
        local env = start()
        env.popupShown = true
        env.fire("GOSSIP_CONFIRM", 801, SURE, 0)
        check(offered(env), how)
        if how == "gone" then
            env.popupShown = false
            env.button.scripts.OnUpdate(env.button)
        else
            env.fire(how)
        end
        check(not offered(env), how)
        -- a press that still arrives does nothing: the question is no longer there
        env.button.scripts.OnClick(env.button)
        equal(count(env, "gossip.SelectOption"), 0, how)
        equal(env.AKForeverFastTurninDB.always, nil, how)
    end

    -- a client that cannot say whether the dialog is up: the button stays until the game says the question is over
    local env = start({ without = { "StaticPopup_FindVisible" } })
    env.fire("GOSSIP_CONFIRM", 801, SURE, 0)
    env.button.scripts.OnUpdate(env.button)
    check(offered(env))
    -- a new question that is not for the button (it costs gold) takes the old question's button with it
    env.fire("GOSSIP_CONFIRM", 803, "Are you sure you wish to pay?", 100)
    check(not offered(env), "the button was for the question before")
    env.button.scripts.OnClick(env.button)
    equal(count(env, "gossip.SelectOption"), 0)
    -- a question that tells nothing about itself gets no button
    local SECRET = {}
    local hidden = start({ secret = SECRET })
    hidden.fire("GOSSIP_CONFIRM", SECRET, SURE, 0)
    hidden.fire("GOSSIP_CONFIRM", 801, SURE, SECRET)
    check(not offered(hidden))
    -- the words kept secret: still a question to accept, named "?"
    hidden.fire("GOSSIP_CONFIRM", 801, SECRET, 0)
    check(offered(hidden))
    hidden.button.scripts.OnClick(hidden.button)
    equal(hidden.AKForeverFastTurninDB.always[801].text, "?")
end)

------------------------------------------------------------------------
-- The shop (the user, 2026-11-17, after trying Kurvelk Shadowhoof: his one line is a vendor's, and the
-- "Are you sure you wish to exchange 15 Merchant's Favor for the following item?" is the shop's own)
------------------------------------------------------------------------
local VENDOR = 132060 -- the coin bag of a vendor's line
local BUY_DIALOG = "CONFIRM_PURCHASE_TOKEN_ITEM"
local RECEIPT, BANNER = 250001, 250002

local function shop(env)
    env.npcName = "Kurvelk Shadowhoof"
    env.wares = { [3] = { id = RECEIPT, name = "Forged Delivery Receipt" }, [4] = { id = BANNER, name = "Supply Banner" } }
end

scenario("a vendor whose only line opens the shop - Kurvelk Shadowhoof's \"What are you offering?\" - has it said for him; not inside a dungeon, and not next to a quest", function()
    local n, env = said({ options = { line("What are you offering?", nil, { icon = VENDOR }) } })
    equal(n, 1, "the shop opens")
    check(logged(env, 'Velarok Windblade: said "What are you offering?"'))
    n = said({ options = { line("What are you offering?", nil, { icon = VENDOR }), line("Goodbye.", nil, { orderIndex = 1 }) } })
    equal(n, 0, "two lines")
    n = said({ options = { line("What are you offering?", nil, { icon = VENDOR }) },
        available = { { questID = 7001, title = "A New Errand", repeatable = false } } })
    equal(n, 0, "a quest first")
    env = start()
    talker(env, { { options = { line("What are you offering?", nil, { icon = VENDOR }) } } })
    env.instance = true
    env.talk()
    equal(count(env, "gossip.SelectOptionByIndex"), 0, "inside a dungeon")
    env = start()
    talker(env, { { options = { line("What are you offering?", nil, { icon = VENDOR }) } } })
    env.slash("talk off")
    env.talk()
    equal(count(env, "gossip.SelectOptionByIndex"), 0, "talk off")
end)

scenario("buying for a currency: the shop's \"Are you sure you wish to exchange...\" gets the \"Accept from now on\" button - pressed, the item is bought now and never asked about again; every other item still asks", function()
    local env = start()
    shop(env)
    env.buy(3, 1)
    equal(count(env, "BuyMerchantItem"), 0, "asked: nothing bought for you")
    check(offered(env), "the button is offered")
    equal(env.button.text, "Accept from now on")
    env.button.scripts.OnUpdate(env.button)
    equal(env.button.anchor, env.popup, "under the shop's dialog")

    env.button.scripts.OnClick(env.button)
    equal(table.concat(env.calls, ", "), "BuyMerchantItem 3 1, StaticPopup_Hide " .. BUY_DIALOG, "what the dialog's Yes calls, then the dialog goes")
    check(not offered(env))
    equal(env.AKForeverFastTurninDB.buys[RECEIPT].name, "Forged Delivery Receipt")
    check(printed(env, "buying Forged Delivery Receipt is confirmed for you from now on"), table.concat(env.printed, " | "))
    check(logged(env, "Kurvelk Shadowhoof: bought 1 x Forged Delivery Receipt - and from now on"), env.AKForeverFastTurninDB.log[1] and env.AKForeverFastTurninDB.log[1].text)

    -- the next ones: bought as the dialog comes up, five at a time too
    env.buy(3, 5)
    equal(count(env, "BuyMerchantItem 3 5"), 1)
    equal(env.popups[BUY_DIALOG], nil, "the dialog is put away")
    check(not offered(env))
    check(logged(env, "Kurvelk Shadowhoof: bought 5 x Forged Delivery Receipt - as you chose, from now on"))
    env.buy(3)
    equal(count(env, "BuyMerchantItem 3 nil"), 1, "no number: one, as Blizzard's Yes passes it")
    -- another item of the same shop still asks
    env.buy(4, 1)
    equal(count(env, "BuyMerchantItem 4"), 0)
    check(offered(env))

    -- kept for the next session; listed and forgotten with the questions
    local again = start({ db = env.AKForeverFastTurninDB })
    shop(again)
    again.buy(3, 2)
    equal(count(again, "BuyMerchantItem 3 2"), 1, "kept")
    again.slash("always")
    check(printed(again, "buying Forged Delivery Receipt"), table.concat(again.printed, " | "))
    again.slash("always clear")
    equal(next(again.AKForeverFastTurninDB.buys), nil)
    again.buy(3, 2)
    equal(count(again, "BuyMerchantItem"), 1, "forgotten: asked again")
    check(offered(again))
end)

scenario("it buys only what Blizzard asked about and you chose: nothing after a purchase made without a question, nothing that also costs gold, not with Shift held or switched off, not once the place holds another item", function()
    local function chosen(prepare)
        local env = start({ db = { buys = { [RECEIPT] = { name = "Forged Delivery Receipt" } } } })
        shop(env)
        if prepare then prepare(env) end
        return env
    end
    -- Blizzard bought it without asking: not bought a second time
    local env = chosen()
    env.buy(3, 1, true)
    equal(count(env, "BuyMerchantItem"), 1, "Blizzard's own purchase, and no other")
    -- gold on top of the currency
    env = chosen(function(e) e.wares[3].price = 5000 end)
    env.buy(3, 1)
    equal(count(env, "BuyMerchantItem"), 0, "gold to pay")
    check(not offered(env), "and no button for it")
    equal(env.popups[BUY_DIALOG], true, "the dialog stays for you")
    -- Shift held, the addon off
    env = chosen(function(e) e.shift = true end)
    env.buy(3, 1)
    equal(count(env, "BuyMerchantItem"), 0, "Shift"); check(not offered(env))
    env = chosen()
    env.slash("off")
    env.buy(3, 1)
    equal(count(env, "BuyMerchantItem"), 0, "off"); check(not offered(env))
    -- a client that cannot say whether the dialog is up: it might buy what Blizzard already bought
    env = start({ db = { buys = { [RECEIPT] = { name = "Forged Delivery Receipt" } } }, without = { "StaticPopup_FindVisible" } })
    shop(env)
    env.buy(3, 1)
    equal(count(env, "BuyMerchantItem"), 0, "cannot tell")
    -- what is at that place cannot be read, or is secret
    local SECRET = {}
    env = start({ secret = SECRET })
    shop(env)
    env.wares[3] = nil
    env.buy(3, 1)
    check(not offered(env), "no item there")
    env.MerchantFrame.itemIndex = SECRET
    env.wares[SECRET] = { id = RECEIPT, name = "Forged Delivery Receipt" }
    env.hooks.MerchantFrame_ConfirmExtendedItemCost()
    check(not offered(env), "a secret place")
    -- what it costs in gold is not told: it might cost some
    env = start()
    shop(env)
    env.C_MerchantFrame = false
    env.buy(3, 1)
    check(not offered(env), "the price cannot be read")
    env.GetMerchantItemInfo = function() return "Forged Delivery Receipt", 134400, 0 end -- (the older call: name, texture, price)
    env.buy(3, 1)
    check(offered(env), "read from the older call: no gold")
    -- an offer for one item goes when the next purchase is not one for the button
    env = start()
    shop(env)
    env.buy(4, 1)
    check(offered(env))
    env.wares[3].price = 5000
    env.buy(3, 1)
    check(not offered(env), "the button was for the item before")
    env.button.scripts.OnClick(env.button)
    equal(count(env, "BuyMerchantItem"), 0)
    -- a client that cannot buy: nothing is claimed
    env = start({ db = { buys = { [RECEIPT] = { name = "Forged Delivery Receipt" } } }, without = { "BuyMerchantItem" } })
    shop(env)
    env.buy(3, 1)
    equal(#env.AKForeverFastTurninDB.log, 0, "nothing bought, nothing said")

    -- the button goes with the dialog and with the shop; a press that still arrives buys nothing
    for _, how in ipairs({ "MERCHANT_CLOSED", "gone" }) do
        env = start()
        shop(env)
        env.buy(3, 1)
        check(offered(env), how)
        if how == "gone" then
            env.popups[BUY_DIALOG] = nil
            env.button.scripts.OnUpdate(env.button)
        else
            env.fire(how)
        end
        check(not offered(env), how)
        env.button.scripts.OnClick(env.button)
        equal(count(env, "BuyMerchantItem"), 0, how)
    end
    -- the place holds another item by the time the button is pressed: nothing bought, nothing remembered
    env = start()
    shop(env)
    env.buy(3, 1)
    env.wares[3] = { id = BANNER, name = "Supply Banner" }
    env.button.scripts.OnClick(env.button)
    equal(count(env, "BuyMerchantItem"), 0, "another item now")
    equal(env.AKForeverFastTurninDB.buys, nil)

    -- a client without the shop's function or without hooks loads and works as before
    env = start({ without = { "hooksecurefunc" } })
    env = start({ without = { "MerchantFrame_ConfirmExtendedItemCost" } })
    kurvelk(env)
    env.talk()
    equal(env.confirmed, 1)
end)

-- Winter Veil. env.look(npc id, name) = the player targets that NPC (nil: nothing). opts.refuses = the
-- client refuses an emote: "plain" = outside a key press, "always" = inside one too. opts.far = the kiss
-- brings nothing; else it brings the debuff (env.debuffs[26218]).
local function winterVeil(opts)
    opts = opts or {}
    local env, ns = start(opts)
    local guid, who
    local inKey = false
    env.debuffs = {}
    env.UnitGUID = function(unit) return unit == "target" and guid or nil end
    local npcName = env.UnitName
    env.UnitName = function(unit)
        if unit == "target" then return who end
        return npcName(unit)
    end
    env.fighting = false
    env.InCombatLockdown = function() return env.fighting end
    env.C_Spell = { GetSpellName = function(id) return id == 26218 and "Mistletoe" or nil end }
    env.C_UnitAuras = {
        GetPlayerAuraBySpellID = function(id) return env.debuffs[id] end,
        GetAuraDataBySpellName = function(unit, name, filter)
            return unit == "player" and filter == "HARMFUL" and env.debuffs[name] or nil
        end,
    }
    env.locked = false
    env.C_ChatInfo = {
        InChatMessagingLockdown = function() return env.locked end,
        PerformEmote = function(emote, target, quiet)
            if opts.refuses == "always" or (opts.refuses == "plain" and not inKey) then
                env.calls[#env.calls + 1] = "refused"
                env.fire("ADDON_ACTION_BLOCKED", "AKForeverFastTurnin", "UNKNOWN()")
                return false
            end
            env.calls[#env.calls + 1] = "kiss " .. tostring(emote) .. " " .. tostring(target) .. " " .. tostring(quiet)
            if not opts.far then env.debuffs[26218] = {} end
            return true
        end,
    }
    -- the key frame: the second plain frame the addon makes
    local make = env.CreateFrame
    env.CreateFrame = function(kind, name, ...)
        local frame = make(kind, name, ...)
        if name == "AKForeverFastTurninKeys" then
            env.keyFrames = (env.keyFrames or 0) + 1
            env.keys = frame
            function frame:SetPropagateKeyboardInput(on) self.passesOn = on and not opts.swallows end
            function frame:GetPropagateKeyboardInput() return self.passesOn end
            function frame:EnableKeyboard(on) self.hears = on end
        end
        return frame
    end
    env.press = function(key)
        if env.keys and env.keys.hears then
            check(env.keys.passesOn, "a key was swallowed")
            inKey = true
            env.keys.scripts.OnKeyDown(env.keys, key)
            inKey = false
        end
    end
    env.look = function(id, name, kind, spawn)
        guid = id and ((kind or "Creature") .. "-0-4615-0-1234-" .. id .. "-" .. (spawn or "0000ABCDEF")) or nil
        who = name
        env.fire("PLAYER_TARGET_CHANGED")
    end
    env.wait = function(seconds)
        env.now = env.now + seconds
        env.runTimers()
    end
    return env, ns
end

local function logged(env, text)
    for _, line in ipairs(env.AKForeverFastTurninDB.log) do
        if line.text:find(text, 1, true) then return true end
    end
    return false
end

scenario("a Winter Reveler you target (the user: \"when you look at a winter reveler and don't have the mistletoe debuff you should automatically /kiss that npc\") gets one /kiss, and none while the Mistletoe is on you", function()
    local env = winterVeil()
    env.look(15760, "Winter Reveler")
    equal(table.concat(env.calls, ", "), "kiss KISS nil true", "the kiss, at the target")
    check(logged(env, "Winter Reveler: kissed"), "in the log")
    env.wait(3)
    env.look(nil); env.wait(10); env.look(15760, "Winter Reveler"); env.wait(10)
    equal(count(env, "kiss"), 1, "the Mistletoe is on: no second one")
    env.debuffs = {}
    env.look(15760, "Winter Reveler")
    equal(count(env, "kiss"), 2, "an hour later")
    equal(env.keyFrames, nil, "no frame that hears keys unless the client asks for one")
    -- the debuff under another number is known by its name
    env = winterVeil()
    env.debuffs.Mistletoe = {}
    env.look(15760, "Winter Reveler")
    equal(#env.calls, 0, "by name")
    -- a Reveler with another number is known by the NPC's name
    env = winterVeil()
    env.look(99999, "Winter Reveler")
    equal(count(env, "kiss"), 1, "another Reveler")
    -- and one with another name (a client in another language) by the number
    env = winterVeil()
    env.look(15760, "Winterhauchfeiernder")
    equal(count(env, "kiss"), 1, "by number")
end)

scenario("nobody else is kissed, and not with Shift, switched off, in a fight, in a chat lockdown, or where the debuff cannot be read", function()
    local SECRET = {}
    local env = winterVeil({ secret = SECRET })
    env.look(256386, "Dokimi"); env.look(nil); env.look(15760, "Winter Reveler", "Pet")
    env.UnitGUID = function() return "Player-4615-0012ABCD" end
    env.look(1, "Winter Reveler")
    env.UnitGUID = function() return SECRET end
    env.look(1, "Winter Reveler")
    equal(#env.calls, 0, "another NPC, nothing, a pet, a player of that name, a secret one")

    env = winterVeil(); env.shift = true
    env.look(15760, "Winter Reveler"); equal(#env.calls, 0, "Shift")
    env = winterVeil(); env.slash("off")
    env.look(15760, "Winter Reveler"); equal(#env.calls, 0, "the addon off")
    env = winterVeil(); env.slash("kiss off")
    check(printed(env, "kiss: off"))
    env.look(15760, "Winter Reveler"); equal(#env.calls, 0, "kisses off")
    env.slash("kiss on"); env.look(15760, "Winter Reveler"); equal(count(env, "kiss"), 1, "on again")
    env = winterVeil(); env.locked = true
    env.look(15760, "Winter Reveler"); equal(#env.calls, 0, "chat lockdown")
    env = winterVeil(); env.C_UnitAuras = false
    env.look(15760, "Winter Reveler"); equal(#env.calls, 0, "no way to read debuffs")
    env = winterVeil({ secret = SECRET }); env.debuffs[26218] = SECRET
    env.look(15760, "Winter Reveler"); equal(#env.calls, 0, "a secret debuff is a debuff")
    env = winterVeil(); env.C_ChatInfo = false
    env.look(15760, "Winter Reveler"); equal(#env.calls, 0, "no emote call")
    -- in a fight nothing; when it is over, the Reveler still targeted gets it
    env = winterVeil(); env.fighting = true
    env.look(15760, "Winter Reveler"); equal(#env.calls, 0, "in a fight")
    env.fighting = false; env.fire("PLAYER_REGEN_ENABLED")
    equal(count(env, "kiss"), 1, "after it")
end)

scenario("a kiss that brings no Mistletoe is tried again while the Reveler stays the target, three times in all, never two within three seconds", function()
    local env = winterVeil({ far = true })
    env.look(15760, "Winter Reveler")
    equal(count(env, "kiss"), 1)
    for _ = 1, 5 do env.wait(3) end
    equal(count(env, "kiss"), 3, "three and no more")
    check(logged(env, "no Mistletoe came"))
    -- looked away: the timer of the earlier look does nothing
    env = winterVeil({ far = true })
    env.look(15760, "Winter Reveler"); env.look(256386, "Dokimi"); env.wait(3)
    equal(count(env, "kiss"), 1, "looked away")
    -- away and straight back: not at once, but after the gap
    env = winterVeil({ far = true })
    env.look(15760, "Winter Reveler"); env.now = env.now + 1
    env.look(nil); env.look(15760, "Winter Reveler")
    equal(count(env, "kiss"), 1, "a second later")
    env.wait(2)
    equal(count(env, "kiss"), 2, "three seconds after the first, and once")
end)

scenario("two Revelers (the user: \"try to get a quick second\"): with '/akft kiss double on' the other one is kissed the moment you target it, while no Mistletoe has come; each once in three seconds; off unless switched on", function()
    local A, B = "00000000AA", "00000000BB"
    local function reveler(env, spawn) env.look(15760, "Winter Reveler", nil, spawn) end

    local env = winterVeil({ far = true, db = { kissDouble = true } })
    reveler(env, A); env.now = env.now + 0.4
    reveler(env, B)
    equal(count(env, "kiss"), 2, "the other one at once")
    check(logged(env, "the other one kissed 0.40 s after the first"))
    env.now = env.now + 0.4
    reveler(env, A); reveler(env, B)
    equal(count(env, "kiss"), 2, "neither again so soon")
    env.debuffs[26218] = {}
    env.wait(0.1)
    check(logged(env, "Mistletoe 0.90 s after the first kiss"), "how long there was")
    env.wait(5)
    equal(count(env, "kiss"), 2, "and then the Mistletoe is on")

    -- the Mistletoe was faster than you: no second kiss
    env = winterVeil({ db = { kissDouble = true } })
    reveler(env, A); reveler(env, B)
    equal(count(env, "kiss"), 1, "too late")

    -- where a kiss needs a key press, each has its own
    env = winterVeil({ refuses = "plain", far = true, db = { kissKey = true, kissDouble = true } })
    reveler(env, A); env.press("W"); reveler(env, B); env.press("D")
    equal(count(env, "kiss"), 2, "a key each")

    -- off unless switched on: the gap counts for every Reveler, and nothing is timed
    env = winterVeil({ far = true })
    reveler(env, A); env.now = env.now + 0.4
    reveler(env, B)
    equal(count(env, "kiss"), 1, "off: three seconds between any two")
    env.wait(2.6)
    equal(count(env, "kiss"), 2, "off: then the one looked at")
    check(not logged(env, "after the first"), "off: no times")
end)

scenario("'/akft kiss double on' says what Blizzard has called it, is kept, and is neither switched on by '/akft kiss on' nor stronger than '/akft kiss off'", function()
    local env = winterVeil()
    env.slash("kiss on")
    equal(env.AKForeverFastTurninDB.kissDouble, nil, "kiss on is not double on")
    env.slash("kiss double")
    check(printed(env, "kiss double: off")); equal(env.AKForeverFastTurninDB.kissDouble, nil, "asking changes nothing")
    check(not printed(env, "account penalties"))
    env.slash("kiss double on")
    check(printed(env, "kiss double: on")); check(printed(env, "account penalties"), "the risk")
    equal(env.AKForeverFastTurninDB.kissDouble, true, "kept"); equal(env.AKForeverFastTurninDB.kiss, true, "kisses as they were")
    env.slash("kiss off")
    env.look(15760, "Winter Reveler", nil, "00000000AA"); env.look(15760, "Winter Reveler", nil, "00000000BB")
    equal(#env.calls, 0, "kisses off")
    env.slash("kiss double off")
    equal(env.AKForeverFastTurninDB.kissDouble, false); equal(env.AKForeverFastTurninDB.kiss, false, "still off")
end)

scenario("a client that refuses the plain kiss is asked once: from then on the kiss goes out inside the next key press, also next session", function()
    local env = winterVeil({ refuses = "plain" })
    env.look(15760, "Winter Reveler")
    equal(table.concat(env.calls, ", "), "refused"); equal(env.AKForeverFastTurninDB.kissKey, true, "remembered")
    env.wait(3)
    equal(count(env, "refused"), 1, "not asked again outside a key press")
    env.press("W")
    equal(count(env, "kiss"), 1, "inside the key press")
    env.press("A")
    equal(count(env, "kiss"), 1, "one")

    -- next session: no refusal at all; a held key's repeat is no key press; the target is looked at again
    env = winterVeil({ refuses = "plain", db = { kissKey = true } })
    env.look(15760, "Winter Reveler"); env.look(256386, "Dokimi")
    env.press("W")
    equal(#env.calls, 0, "looked away before the key")
    env.look(15760, "Winter Reveler"); env.now = env.now + 0.5
    env.press("W")
    equal(#env.calls, 0, "W is held")
    env.press("D")
    equal(table.concat(env.calls, ", "), "kiss KISS nil true"); equal(env.keyFrames, 1, "one frame")

    -- a client that does not confirm that keys are passed on: the frame hears none
    env = winterVeil({ refuses = "plain", db = { kissKey = true }, swallows = true })
    env.look(15760, "Winter Reveler")
    env.look(nil); env.look(15760, "Winter Reveler")
    check(env.keys.hears ~= true); equal(#env.calls, 0); equal(env.keyFrames, 1, "and no second frame")
end)

scenario("refused inside a key press too: no more kisses this session; another addon's refusal, or one long after a kiss, means nothing", function()
    local env = winterVeil({ refuses = "always", db = { kissKey = true } })
    env.look(15760, "Winter Reveler"); env.press("W")
    equal(count(env, "refused"), 1)
    env.wait(3); env.press("A"); env.look(nil); env.wait(5); env.look(15760, "Winter Reveler"); env.press("S")
    equal(count(env, "refused"), 1, "left alone")
    check(logged(env, "no more this session"))

    env = winterVeil()
    env.fire("ADDON_ACTION_BLOCKED", "AKForeverFastTurnin", "X")
    env.look(15760, "Winter Reveler")
    env.fire("ADDON_ACTION_BLOCKED", "SomeoneElse", "X")
    env.now = env.now + 2
    env.fire("ADDON_ACTION_BLOCKED", "AKForeverFastTurnin", "X")
    equal(env.AKForeverFastTurninDB.kissKey, nil)
end)

print(string.format("\n%d passed, %d failed", passed, #failures))
if #failures > 0 then
    os.exit(1)
end
