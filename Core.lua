-- AKForeverFastTurnin - the clicks of a repeatable hand-in, made for you (the user, 2026-11-16: "to help
-- turnin things that you end up talking through npc dialog and clicking through stuff like waylaid
-- crates ... the dokimi npc should automatically accept the a sealed crate quest").
--
-- WHAT IT CLICKS THROUGH: a quest the game calls repeatable (the NPC's list says so, or the quest log
-- does), plus the quests of Quests.lua whatever the game calls them - the eight "A Sealed Crate" quests
-- and the Craftsman's Writs. Every other quest is the player's, every step of it.
--
-- ESCORTS (the user, 2026-11-16: "can we also include starting escort quests"): the escorts of Quests.lua
-- are STARTED for you - picked from the NPC's list and accepted - and when someone in the party starts
-- one, the game's "would you like to as well?" is answered yes (QUEST_ACCEPT_CONFIRM -> ConfirmAcceptQuest,
-- what the Yes button of Blizzard's QUEST_ACCEPT dialog calls). Handing an escort in stays yours.
-- The quests of Quests.never are never started and never joined ("make sure this does not work for the
-- escort quest inside of RFD"; 2026-12-03: "fast turn in needs to NOT work on grark larkrub - that is a
-- two step turn in and everyone needs to wait"). '/akft escorts off' leaves all of them to you.
--
-- TALK (the user, 2026-11-17: "should click through quest dialog like velarok"): where an NPC's page has
-- exactly one thing to say, plain talk, and no quest to pick up or hand in, the line is said for you -
-- page after page, as Velarok Windblade's story goes. Never inside a dungeon or raid, where one line can
-- start a fight. '/akft talk off' leaves what you say to you. A line the game answers with "Are you
-- sure you wish...?" is confirmed when this addon said the line; one you clicked yourself gets a button
-- under the dialog, "Accept from now on" (see the section of that name below). A vendor's only line
-- opens the shop the same way, and the shop's "Are you sure you wish to exchange...?" has the button too:
-- an item it was pressed for is bought without the question from then on.
--
-- KISSES (the user, 2026-12-15): a Winter Reveler you target gets a /kiss while you have no Mistletoe debuff -
-- see the section of that name below. '/akft kiss off' leaves them to you. '/akft kiss double on' (off
-- unless you say so) kisses a second Reveler at once, for a second gift.
--
-- HOW: nothing is remembered about "where we are". Each window the game opens is looked at on its own
-- and gets the one click a person would make there:
--     the NPC's list (GOSSIP_SHOW / the older QUEST_GREETING)  -> open a quest that is ready to hand
--                                                                  in, else one to pick up
--     the quest's offer (QUEST_DETAIL)                           -> Accept
--     "do you have it?" (QUEST_PROGRESS)                         -> Continue, when everything is there
--     the reward (QUEST_COMPLETE)                                -> Complete, when there is nothing to
--                                                                  choose and nothing to pay
-- So several crates go one after another for as long as the NPC's window keeps coming back, and where
-- it does not, talking to the NPC again carries on from wherever things stand.
--
-- WHERE IT STOPS: Shift held, '/akft off', a choice of rewards, a hand-in that costs gold, things still
-- missing, a sealed crate quest whose crate is not in the bags (accepting those would fill the quest
-- log with crates you do not have), and a window that comes back without anything having happened.
--
-- None of the calls is protected (read in the Forever client's GossipInfoDocumentation.lua and
-- Mainline/QuestFrame.lua, 2026-11-16: Blizzard's own buttons call the very same functions).
local ADDON, ns = ...
ns.name = ADDON

local GOLD = "|cffffd100"
local R = "|r"
local PREFIX = GOLD .. "FastTurnin:" .. R .. " "

local LOG_MAX = 40     -- lines kept (and saved, so they can be read after the session)
local LOG_RECENT = 10  -- a line that is among the last ten is not written again
local STALL_SECONDS = 5

local issecret = type(issecretvalue) == "function" and issecretvalue or nil

local function secret(value)
    return issecret ~= nil and issecret(value) and true or false
end

-- A plain positive whole number (never a secret one), else nil.
function ns.Plain(value)
    if secret(value) then
        return nil
    end
    if type(value) == "number" and value > 0 and value == math.floor(value) then
        return value
    end
    return nil
end

-- true only for a plain true (a secret answer is "not known")
local function yes(value)
    return not secret(value) and value == true
end

-- Calls a global the client may not have; a failed or missing call answers nil.
local function ask(fn, ...)
    if type(fn) ~= "function" then
        return nil
    end
    local ok, a, b, c, d, e = pcall(fn, ...)
    if ok then
        return a, b, c, d, e
    end
    return nil
end

------------------------------------------------------------------------
-- Settings and the log
------------------------------------------------------------------------
local fallback = { enabled = true, log = {} } -- before the saved table is there

local function db()
    return type(AKForeverFastTurninDB) == "table" and AKForeverFastTurninDB or fallback
end

function ns.Enabled()
    return db().enabled ~= false
end

-- One line about what was done or left alone, for '/akft log'. A line that is already among the last
-- few is not written again: an NPC whose window comes back says the same things every time.
-- facts: what the game itself said (kept in the saved file next to the line, never printed).
function ns.Log(text, facts)
    local log = db().log
    if type(log) ~= "table" then
        log = {}
        db().log = log
    end
    for index = math.max(1, #log - LOG_RECENT + 1), #log do
        if type(log[index]) == "table" and log[index].text == text then
            return
        end
    end
    log[#log + 1] = { at = ask(date, "%H:%M:%S") or "", text = text, facts = facts }
    while #log > LOG_MAX do
        table.remove(log, 1)
    end
end

local function name(title, id)
    if secret(title) or type(title) ~= "string" or title == "" then
        title = "?"
    end
    return title .. " (" .. tostring(id) .. ")"
end

------------------------------------------------------------------------
-- Which quests, and whether the crate is there
------------------------------------------------------------------------
local flagged = {} -- [quest id] = true: an NPC's list or the quest's own window marked it as repeatable (this session)
local lacking = {} -- [quest id] = true: its "do you have it?" window said no - not opened again until the bags change
local NOT_REPEATABLE = ": left alone - not repeatable"

-- Does this frequency mean the quest comes again? What Blizzard's own list draws its blue mark for
-- (QuestUtil's IsFrequencyRecurring: daily, weekly, reset by the scheduler). The user's log, 2026-12-02:
-- "Feathers for Nafien (8467): left alone - not repeatable" - a quest that has been repeatable since 2006:
-- on Forever the row's own "repeatable" is not what says so.
local function recurs(frequency)
    if secret(frequency) or type(frequency) ~= "number" then
        return false
    end
    local kinds = type(Enum) == "table" and type(Enum.QuestFrequency) == "table" and Enum.QuestFrequency or nil
    if not kinds then
        return frequency >= 1 and frequency <= 3
    end
    return frequency == kinds.Daily or frequency == kinds.Weekly or frequency == kinds.ResetByScheduler
end

-- the kind the game gives a quest (Enum.QuestClassification), or nil
local function kindOf(id)
    local info = type(C_QuestInfoSystem) == "table" and C_QuestInfoSystem or nil
    local kind = info and ask(info.GetQuestClassification, id) or nil
    if secret(kind) or type(kind) ~= "number" then
        return nil
    end
    return kind
end

local function word(value)
    return secret(value) and "secret" or tostring(value)
end

-- What the game itself says about a quest, for the saved log: read there when a quest was left alone
-- that should not have been. where = what the list's row or the open window said.
local function facts(id, where)
    local log = type(C_QuestLog) == "table" and C_QuestLog or nil
    return where .. "; kind=" .. word(kindOf(id)) .. " log=" .. word(log and ask(log.IsRepeatableQuest, id) or false)
end
local NEVER_TEXT = ": left alone - this one is never started for you"

-- Is this a quest that is never started and never joined for you? By its number; by its name where
-- the game gives no number.
function ns.Never(id, title)
    if id then
        return ns.Quests.never[id] ~= nil
    end
    if secret(title) or type(title) ~= "string" then
        return false
    end
    for _, known in pairs(ns.Quests.never) do
        if known == title then
            return true
        end
    end
    return false
end

function ns.EscortsOn()
    return db().escorts ~= false
end

-- Is this an escort to start for you? (Started only: its hand-in is not ns.Wanted.)
function ns.Starts(id)
    return ns.EscortsOn() and ns.Quests.escorts[id] == true and not ns.Never(id)
end

-- true + why, or false: is this a quest to click through?
function ns.Wanted(id)
    if ns.Never(id) then
        return false
    end
    if ns.Quests.sealed[id] then
        return true, "a sealed crate"
    end
    if ns.Quests.writs[id] then
        return true, "a writ"
    end
    if flagged[id] then
        return true, "repeatable"
    end
    local log = type(C_QuestLog) == "table" and C_QuestLog or nil
    if log and yes(ask(log.IsRepeatableQuest, id)) then
        return true, "repeatable"
    end
    -- the kind "recurring": what Blizzard's own list goes by (QuestUtil's GetQuestIconLookInfo)
    local kinds = type(Enum) == "table" and type(Enum.QuestClassification) == "table" and Enum.QuestClassification or nil
    if kinds and kinds.Recurring ~= nil and kindOf(id) == kinds.Recurring then
        return true, "repeatable"
    end
    return false
end

local function itemCount(what)
    local get = (type(C_Item) == "table" and C_Item.GetItemCount) or GetItemCount
    local count = ask(get, what)
    if secret(count) or type(count) ~= "number" then
        return 0
    end
    return count
end

-- Is the crate this "A Sealed Crate" quest wants in the bags - or, for a listed hand-in that wants
-- several of a thing (count), that many? nil for any other quest (not known, and not in the way). Four
-- of the eight crates have an item number that is not confirmed (see tools/gen_quests.py): those are
-- looked for by their name too.
function ns.Holding(id)
    local crate = ns.Quests.sealed[id]
    if not crate then
        return nil
    end
    local need = crate.count or 1
    if itemCount(crate.item) >= need then
        return true
    end
    return not crate.confirmed and itemCount(crate.name) >= need
end

-- why a listed hand-in is left alone: what is not in the bags
local function missing(id)
    local crate = ns.Quests.sealed[id]
    if crate and crate.count == 1 then
        return ": left alone - " .. crate.name .. " is not in your bags"
    elseif crate and crate.count then
        return ": left alone - " .. crate.count .. " x " .. crate.name .. " are not in your bags"
    end
    return ": left alone - its crate is not in your bags"
end

------------------------------------------------------------------------
-- One click, never the same one twice running
------------------------------------------------------------------------
local last -- { key, at }: the click made last

-- Makes the call unless it is the very click that was made last, a moment ago: then the game did not
-- move on (a full quest log, a refusal, the same event sent twice), and asking again would only spin.
local function click(key, fn, ...)
    local now = ask(GetTime) or 0
    if last and last.key == key and now - last.at < STALL_SECONDS then
        return false
    end
    last = { key = key, at = now } -- (before the call: its answer may arrive before it returns)
    if type(fn) == "function" then
        fn(...)
    end
    return true
end

local function handsOff()
    return not ns.Enabled() or yes(ask(IsShiftKeyDown))
end

------------------------------------------------------------------------
-- The NPC's list
------------------------------------------------------------------------
-- rows: { { id, title, complete (active rows), repeatable, pick = the argument its Select call takes } }
local function fromList(active, available, selectActive, selectAvailable)
    for _, row in ipairs(active) do
        if row.repeatable then
            flagged[row.id] = true
        end
        if row.complete and ns.Wanted(row.id) then
            return click("active:" .. row.id, selectActive, row.pick)
        end
    end
    for _, row in ipairs(available) do
        if row.repeatable then
            flagged[row.id] = true
        end
        if ns.Never(row.id) then
            ns.Log(name(row.title, row.id) .. NEVER_TEXT)
        elseif ns.Starts(row.id) then
            return click("available:" .. row.id, selectAvailable, row.pick)
        elseif not ns.Wanted(row.id) then
            ns.Log(name(row.title, row.id) .. NOT_REPEATABLE, facts(row.id, "list: " .. row.says))
        elseif ns.Holding(row.id) ~= false and not lacking[row.id] then
            return click("available:" .. row.id, selectAvailable, row.pick)
        end
    end
    return false
end

local function gossipRows(list)
    local rows = {}
    if type(list) ~= "table" then
        return rows
    end
    for _, info in ipairs(list) do
        local id = type(info) == "table" and ns.Plain(info.questID)
        if id then
            rows[#rows + 1] = { id = id, title = info.title, complete = yes(info.isComplete),
                repeatable = yes(info.repeatable) or recurs(info.frequency), pick = id,
                says = "repeatable=" .. word(info.repeatable) .. " frequency=" .. word(info.frequency) }
        end
    end
    return rows
end

------------------------------------------------------------------------
-- The one thing to say
------------------------------------------------------------------------
local TALK_ICON = 132053 -- Interface\GossipFrame\GossipGossipIcon: the speech bubble of plain talk
-- Interface\GossipFrame\VendorGossipIcon: a vendor's line opens the shop (the user, 2026-11-17, of Kurvelk
-- Shadowhoof's "What are you offering?": chosen, any NPC whose only line is a vendor's). Seen in his log
-- that day: 132060 on Kurvelk, 132050 on a banker, 132057 on a flight master - Forever keeps the old icons.
local VENDOR_ICON = 132060
local spoken = {}        -- [line] = when it was said: lines that lead round in a circle are said once
local asked              -- the line said last, should the game want it confirmed: { id, who, at }

-- the name of the NPC talked to
function ns.NpcName()
    local who = ask(UnitName, "npc")
    if secret(who) or type(who) ~= "string" or who == "" then
        return "The NPC"
    end
    return who
end

function ns.TalkOn()
    return db().talk ~= false
end

-- Is a quest waiting on this page - one to pick up, or one ready to hand in? nil where the game does
-- not let the lists be read. (A quest of yours that is not finished is not waiting: often the line is
-- the very thing it asks for.)
local function waiting(active, available)
    if secret(active) or secret(available) or type(active) ~= "table" or type(available) ~= "table" then
        return nil
    end
    if #available > 0 then
        return true
    end
    for _, info in ipairs(active) do
        if type(info) ~= "table" or secret(info.isComplete) or info.isComplete then
            return true
        end
    end
    return false
end

local SEEN = { "name", "icon", "overrideIconID", "status", "flags", "spellID", "orderIndex", "selectOptionWhenOnlyOption" }

-- Why this line is not said for you: nil when it is plain talk that is free to say, "" when there is
-- nothing worth a line in the log (the game keeps it secret, or picks the line itself).
local function unsayable(option)
    for _, key in ipairs(SEEN) do
        if secret(option[key]) then
            return ""
        end
    end
    if type(option.name) ~= "string" or option.name == "" or option.selectOptionWhenOnlyOption == true then
        return ""
    end
    local enum = type(Enum) == "table" and Enum or {}
    local available = type(enum.GossipOptionStatus) == "table" and enum.GossipOptionStatus.Available or 0
    if option.status ~= available then
        return "it cannot be said right now"
    end
    local icon = option.overrideIconID or option.icon
    if icon ~= TALK_ICON and icon ~= VENDOR_ICON then
        return "not plain talk (icon " .. tostring(icon) .. ")" -- a trainer's, a banker's, a flight master's...
    end
    if option.spellID ~= nil then
        return "it casts a spell"
    end
    local movie = type(enum.GossipOptionRecFlags) == "table" and ns.Plain(enum.GossipOptionRecFlags.PlayMovieLabelPrepend)
    if movie and type(option.flags) == "number" and math.floor(option.flags / movie) % 2 == 1 then
        return "it plays a movie"
    end
    return nil
end

-- An NPC's page with exactly one thing to say and no quest waiting (the user, 2026-11-17: "should click
-- through quest dialog like velarok" - Velarok Windblade's story, a page per line): the line is said,
-- page after page, until a page has more than one line, a quest, or nothing. Never inside a dungeon or
-- raid (his choice: there one line often starts a fight or an event).
local function talk(gossip, active, available)
    if not ns.TalkOn() or type(gossip.SelectOptionByIndex) ~= "function" then
        return
    end
    local options = ask(gossip.GetOptions)
    if secret(options) or type(options) ~= "table" or #options ~= 1 or type(options[1]) ~= "table" then
        return
    end
    if waiting(active, available) ~= false then
        return
    end
    local option = options[1]
    local why = unsayable(option)
    if why == "" then
        return
    end
    local who = ns.NpcName()
    local line = "\"" .. option.name .. "\""
    if why then
        ns.Log(who .. ": " .. line .. " left alone - " .. why)
        return
    end
    local inside = ask(IsInInstance)
    if secret(inside) or inside ~= false then -- (only a plain "no" counts as outside)
        if not secret(inside) and inside == true then
            ns.Log(who .. ": " .. line .. " left alone - inside a dungeon or raid one line can start a fight")
        end
        return
    end
    local key = tostring(ns.Plain(option.gossipOptionID) or option.name)
    local now = ask(GetTime) or 0
    for said, at in pairs(spoken) do
        if now - at >= STALL_SECONDS then
            spoken[said] = nil
        end
    end
    if spoken[key] then
        return
    end
    spoken[key] = now -- (before the call: the next page may arrive before it returns)
    local id = ns.Plain(option.gossipOptionID)
    asked = id and { id = id, who = who, at = now } or nil -- should the game want this line confirmed
    ns.Log(who .. ": said " .. line)
    -- what the line's own button calls in Blizzard's window (GossipOptionButtonMixin:OnClick)
    gossip.SelectOptionByIndex(type(option.orderIndex) == "number" and option.orderIndex or 0)
end

------------------------------------------------------------------------
-- "Are you sure you wish...?"
------------------------------------------------------------------------
-- Some lines are answered by the game with a question (GOSSIP_CONFIRM: the line's number, the words, a
-- price) and Blizzard's dialog with Accept and Cancel. The user, 2026-11-17: "auto accept the 'are you
-- sure you wish...' dialog on mobs like kurvelk shadowhoof" - chosen: only after a line this addon said
-- itself; then "maybe add an 'auto accept from now on' option for those": a question left to you gets a
-- button of ours under the dialog, and one pressed there is accepted from then on, whoever clicked the
-- line. Never one that costs gold; Shift and '/akft talk off' leave every one of them to you.
-- Accepting is what the dialog's own Accept button calls: C_GossipInfo.SelectOption(id, "", true).
local offer  -- the question on screen that is left to you: { dialog = Blizzard's dialog, press = what the button does }
local button -- "Accept from now on"
local under  -- Blizzard's dialog the button hangs under now

-- That dialog of Blizzard's while it is on screen; nil: it is not; false: this client cannot say
local function visible(name)
    if type(StaticPopup_FindVisible) ~= "function" then
        return false
    end
    return ask(StaticPopup_FindVisible, name)
end

function ns.HideOffer()
    offer = nil
    if button then
        button:Hide()
    end
end

local function confirm(id, who, words, how)
    ns.Log(who .. ": confirmed \"" .. words .. "\"" .. how)
    C_GossipInfo.SelectOption(id, "", true)
    -- the question is answered: Blizzard's dialog can go - now, and once more a moment later, in case its
    -- own handler shows the dialog after ours ran (unless by then a new question is waiting for you)
    ask(StaticPopup_Hide, "GOSSIP_CONFIRM")
    if type(C_Timer) == "table" then
        ask(C_Timer.After, 0, function()
            if not offer then
                ask(StaticPopup_Hide, "GOSSIP_CONFIRM")
            end
        end)
    end
end

local ALWAYS_HELP = GOLD .. "/akft always" .. R .. " lists these, " .. GOLD .. "/akft always clear" .. R .. " forgets them."

-- the list a choice "from now on" is kept in (db.always: questions, db.buys: purchases)
local function kept(name)
    local saved = db()
    if type(saved[name]) ~= "table" then
        saved[name] = {}
    end
    return saved[name]
end

-- the button pressed: what is asked is accepted now, and for you from now on
function ns.AcceptAlways()
    local question = offer
    ns.HideOffer()
    if question then
        question.press()
    end
end

local function showOffer()
    if not button then
        if type(CreateFrame) ~= "function" then
            return
        end
        button = CreateFrame("Button", "AKForeverFastTurninAlways", UIParent, "UIPanelButtonTemplate")
        button:SetSize(190, 22)
        button:SetFrameStrata("DIALOG")
        button:SetText("Accept from now on")
        button:SetScript("OnClick", function()
            ns.AcceptAlways()
        end)
        -- (runs only while the button shows) it follows Blizzard's dialog and goes when the dialog goes
        button:SetScript("OnUpdate", function(self)
            local shown = nil
            if offer then
                shown = visible(offer.dialog) -- (false: this client cannot say - the button stays)
            end
            if shown == nil then
                ns.HideOffer()
            elseif shown and under ~= shown then
                under = shown
                self:ClearAllPoints()
                self:SetPoint("TOP", shown, "BOTTOM", 0, -2)
            end
        end)
    end
    under = nil
    button:ClearAllPoints()
    button:SetPoint("TOP", UIParent, "TOP", 0, -250) -- until the dialog is found
    button:Show()
end

function ns.OnTalkConfirm(gossipID, text, cost)
    ns.HideOffer() -- a new question: what was offered for the last one is over
    local gossip = type(C_GossipInfo) == "table" and C_GossipInfo or nil
    if handsOff() or not ns.TalkOn() or not gossip or type(gossip.SelectOption) ~= "function" then
        return
    end
    local id = ns.Plain(gossipID)
    if not id or secret(cost) or type(cost) ~= "number" then
        return -- which line, or what it costs, is not told
    end
    local now = ask(GetTime) or 0
    local own = asked ~= nil and asked.id == id and now - asked.at < STALL_SECONDS
    local who = own and asked.who or ns.NpcName()
    local words = (secret(text) or type(text) ~= "string" or text == "") and "?" or text
    local always = type(db().always) == "table" and db().always[id] ~= nil
    if own then
        asked = nil -- (one answer a line)
    end
    if cost > 0 then
        if own or always then
            ns.Log(who .. ": \"" .. words .. "\" left alone - it costs gold")
        end
        return
    end
    if own then
        confirm(id, who, words, "")
    elseif always then
        confirm(id, who, words, " - as you chose, from now on")
    else
        offer = { dialog = "GOSSIP_CONFIRM", press = function()
            kept("always")[id] = { who = who, text = words, at = ask(date, "%Y-%m-%d") or "" }
            print(PREFIX .. who .. ": \"" .. words .. "\" is accepted for you from now on. " .. ALWAYS_HELP)
            confirm(id, who, words, " - and from now on")
        end }
        showOffer()
    end
end

------------------------------------------------------------------------
-- The shop: "Are you sure you wish to exchange ... for the following item?"
------------------------------------------------------------------------
-- What Blizzard's merchant window asks before something is bought for a currency (CONFIRM_PURCHASE_TOKEN_
-- ITEM - at Kurvelk Shadowhoof every Forged Delivery Receipt for 15 Merchant's Favor). The user,
-- 2026-11-17: confirmed "Per item, by button": the dialog gets the "Accept from now on" button; an item it
-- was pressed for is bought from then on as the dialog comes up, every other item still asks.
-- The game has no event for this dialog, so Blizzard's own function that raises it is followed with
-- hooksecurefunc (it runs after theirs and leaves theirs untouched). Buying is what the dialog's Yes
-- calls: BuyMerchantItem(MerchantFrame.itemIndex, MerchantFrame.count).
-- Never: an item that also costs gold, the "this purchase is not refundable" dialog, Shift held, or when
-- the client cannot say that the dialog is up (Blizzard buys many things without asking - buying again
-- would buy twice).
local BUY_DIALOG = "CONFIRM_PURCHASE_TOKEN_ITEM"

-- item id and name of what the merchant has at that place, or nil
local function ware(index)
    local link = ask(GetMerchantItemLink, index)
    if secret(link) or type(link) ~= "string" then
        return nil
    end
    local id = tonumber(string.match(link, "item:(%d+)"))
    if not id then
        return nil
    end
    return id, string.match(link, "%[(.-)%]") or ("item " .. id)
end

-- the gold that place asks on top of its currency; nil where the client does not say
local function goldAt(index)
    local info = type(C_MerchantFrame) == "table" and ask(C_MerchantFrame.GetItemInfo, index) or nil
    local price
    if type(info) == "table" then
        price = info.price
    else
        local _, _, old = ask(GetMerchantItemInfo, index)
        price = old
    end
    if secret(price) or type(price) ~= "number" then
        return nil
    end
    return price
end

local function buy(index, count, item, name, who, how)
    if ware(index) ~= item or type(BuyMerchantItem) ~= "function" then
        return false -- that place holds something else by now
    end
    ns.Log(who .. ": bought " .. tostring(count or 1) .. " x " .. name .. how)
    BuyMerchantItem(index, count)
    ask(StaticPopup_Hide, BUY_DIALOG)
    return true
end

-- Blizzard's function has run: it bought, or it asked. Only when its question is on screen is there
-- anything to do.
function ns.OnPurchaseAsk()
    ns.HideOffer()
    if handsOff() or not visible(BUY_DIALOG) then
        return
    end
    local shopFrame = type(MerchantFrame) == "table" and MerchantFrame or nil
    local index = shopFrame and ns.Plain(shopFrame.itemIndex)
    local count = shopFrame and shopFrame.count
    if not index or secret(count) or (count ~= nil and type(count) ~= "number") then
        return
    end
    local item, name = ware(index)
    if not item or goldAt(index) ~= 0 then
        return -- not readable, or gold to pay as well: yours
    end
    local who = ns.NpcName()
    if type(db().buys) == "table" and db().buys[item] ~= nil then
        buy(index, count, item, name, who, " - as you chose, from now on")
        return
    end
    offer = { dialog = BUY_DIALOG, press = function()
        if ware(index) ~= item then
            return
        end
        kept("buys")[item] = { name = name, at = ask(date, "%Y-%m-%d") or "" }
        print(PREFIX .. "buying " .. name .. " is confirmed for you from now on. " .. ALWAYS_HELP)
        buy(index, count, item, name, who, " - and from now on")
    end }
    showOffer()
end

local hooked = false

-- follows Blizzard's purchase function, once; asked again when a shop opens, should it not be there yet
local function followShop()
    if hooked or type(hooksecurefunc) ~= "function" or type(MerchantFrame_ConfirmExtendedItemCost) ~= "function" then
        return
    end
    hooked = pcall(hooksecurefunc, "MerchantFrame_ConfirmExtendedItemCost", function()
        pcall(ns.OnPurchaseAsk)
    end)
end

function ns.OnGossip()
    local gossip = type(C_GossipInfo) == "table" and C_GossipInfo or nil
    if handsOff() or not gossip then
        return
    end
    local active, available = ask(gossip.GetActiveQuests), ask(gossip.GetAvailableQuests)
    if not fromList(gossipRows(active), gossipRows(available), gossip.SelectActiveQuest, gossip.SelectAvailableQuest) then
        talk(gossip, active, available)
    end
end

-- The older window of an NPC that has quests and nothing else to say: the same list, asked for row by row.
function ns.OnGreeting()
    if handsOff() then
        return
    end
    local active, available = {}, {}
    for index = 1, ns.Plain(ask(GetNumActiveQuests)) or 0 do
        local title, complete = ask(GetActiveTitle, index)
        local id = ns.Plain(ask(GetActiveQuestID, index))
        if id then
            active[#active + 1] = { id = id, title = title, complete = yes(complete), pick = index }
        end
    end
    for index = 1, ns.Plain(ask(GetNumAvailableQuests)) or 0 do
        local _, frequency, repeatable, _, questID = ask(GetAvailableQuestInfo, index)
        local id = ns.Plain(questID)
        if id then
            available[#available + 1] = { id = id, title = ask(GetAvailableTitle, index),
                repeatable = yes(repeatable) or recurs(frequency), pick = index,
                says = "repeatable=" .. word(repeatable) .. " frequency=" .. word(frequency) }
        end
    end
    fromList(active, available, SelectActiveQuest, SelectAvailableQuest)
end

------------------------------------------------------------------------
-- The quest's own windows
------------------------------------------------------------------------
-- The number of the quest whose window is open. The window's own word that the quest comes again counts
-- like the list's: an NPC with one quest and nothing to say opens it without ever showing a list.
local function shownQuest()
    local id = ns.Plain(ask(GetQuestID))
    if id and (yes(ask(QuestIsDaily)) or yes(ask(QuestIsWeekly))) then
        flagged[id] = true
    end
    return id
end

-- id and name of the quest whose window is open, when it is one of ours and nothing says hands off
local function openQuest()
    if handsOff() then
        return nil
    end
    local id = shownQuest()
    if not id or not ns.Wanted(id) then
        return nil
    end
    return id, name(ask(GetTitleText), id)
end

function ns.OnDetail()
    if handsOff() then
        return
    end
    local id = shownQuest()
    if not id then
        return
    end
    local title = name(ask(GetTitleText), id)
    if ns.Never(id) then
        ns.Log(title .. NEVER_TEXT)
        return
    end
    local escort = ns.Starts(id)
    if not escort and not ns.Wanted(id) then
        return
    end
    if ns.Holding(id) == false then
        ns.Log(title .. missing(id))
        return
    end
    ns.Log(title .. (escort and ": started - an escort" or ": picked up"))
    if yes(ask(QuestGetAutoAccept)) then
        click("accept:" .. id, AcknowledgeAutoAcceptQuest) -- the game took it already: only the window is left
    else
        click("accept:" .. id, AcceptQuest)
    end
end

function ns.OnProgress()
    if handsOff() then
        return
    end
    local id = shownQuest()
    if not id then
        return
    end
    local title = name(ask(GetTitleText), id)
    if not ns.Wanted(id) then
        if not ns.Never(id) and not ns.Quests.escorts[id] then -- (those are known, and yours to hand in)
            ns.Log(title .. NOT_REPEATABLE, facts(id, "window: daily=" .. word(ask(QuestIsDaily)) .. " weekly=" .. word(ask(QuestIsWeekly))))
        end
        return
    end
    if not yes(ask(IsQuestCompletable)) then
        lacking[id] = true -- (the list leaves it be from here on: see ns.OnBags)
        ns.Log(title .. ": left alone - not everything it asks for is there")
        return
    end
    click("complete:" .. id, CompleteQuest)
end

-- The bags changed: what a hand-in was missing may be there now.
function ns.OnBags()
    if next(lacking) ~= nil then
        lacking = {}
    end
end

function ns.OnComplete()
    local id, title = openQuest()
    if not id then
        return
    end
    local choices = ask(GetNumQuestChoices)
    local money = ask(GetQuestMoneyToGet)
    if secret(choices) or secret(money) then
        return
    end
    choices, money = tonumber(choices) or 0, tonumber(money) or 0
    if choices > 1 then
        ns.Log(title .. ": left alone - a choice of rewards is yours to make")
        return
    end
    if money > 0 then
        ns.Log(title .. ": left alone - handing it in costs gold")
        return
    end
    ns.Log(title .. ": handed in")
    click("reward:" .. id, GetQuestReward, choices == 1 and 1 or 0) -- (what Blizzard's own button passes)
end

------------------------------------------------------------------------
-- Someone in the party starts an escort: "would you like to as well?"
------------------------------------------------------------------------
function ns.OnConfirm(starter, title, questID)
    if handsOff() or not ns.EscortsOn() then
        return
    end
    local id = ns.Plain(questID)
    local known = id
    if not known and not secret(title) and type(title) == "string" and title ~= "" then
        known = title
    end
    if not known then
        return -- which quest is not told: it could be the one that is never joined
    end
    local label = name(title, id or "?")
    if ns.Never(id, title) then
        ns.Log(label .. NEVER_TEXT)
        return
    end
    if type(ConfirmAcceptQuest) ~= "function" then
        return
    end
    if click("confirm:" .. tostring(known), ConfirmAcceptQuest) then
        local who = (not secret(starter) and type(starter) == "string" and starter ~= "") and starter or "someone"
        ns.Log(label .. ": joined - " .. who .. " started it")
        ask(StaticPopup_Hide, "QUEST_ACCEPT") -- the question is answered: Blizzard's dialog can go
    end
end

------------------------------------------------------------------------
-- Winter Revelers: a /kiss for whoever has no Mistletoe yet
------------------------------------------------------------------------
-- The user, 2026-12-15 (the first day of Winter Veil): "when you look at a winter reveler and don't have the
-- mistletoe debuff you should automatically /kiss that npc". Looking at = targeting. The kiss brings a
-- small gift and the debuff Mistletoe, an hour in which no Reveler gives another.
--
-- A kiss from too far away may bring nothing, so while the Reveler stays your target and no Mistletoe has
-- come it is tried again, KISS_TRIES times in all. Not in a fight: there the client hides your debuffs
-- from addons, and "no Mistletoe" would mean nothing.
--
-- MAY AN ADDON DO THIS? C_ChatInfo.PerformEmote carries HasRestrictions in Blizzard's own documentation
-- and nothing says which (read 2026-12-15, build 71427). So it is tried the plain way first. Should the
-- client refuse (ADDON_ACTION_BLOCKED), that is remembered (db.kissKey) and from then on a kiss goes out
-- inside your next key press - what AKForeverNiceWarstomp's yell was proven to need. Refused there too:
-- no more kisses this session.
local REVELER = 15760
local REVELER_NAME = "Winter Reveler"
local MISTLETOE = 26218     -- the debuff
local KISS_GAP = 3          -- seconds from one kiss to the next, at least
local KISS_TRIES = 3        -- kisses for one look at a Reveler
local FRESH_AFTER = 1.5     -- a key that went down less than this ago is held: its repeats are no key press

local kisses = 0            -- for the Reveler looked at now
local kissed                -- the last kiss: { at, key = it went out inside a key press }
local look = 0              -- counts the looks: a timer of an earlier one does nothing
local waitingForKey = false
local kissRefused = false   -- refused inside a key press too
local keys                  -- the frame that hears keys (made only once the client has asked for a key press)
local hearing = false
local lastDown = {}         -- [key] = when it last went down

function ns.KissOn()
    return db().kiss ~= false
end

-- Is the target a Winter Reveler - the NPC, not a player of that name?
local function atReveler()
    local guid = ask(UnitGUID, "target")
    if secret(guid) or type(guid) ~= "string" then
        return false
    end
    local id = tonumber(string.match(guid, "^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-"))
    if not id then
        return false
    end
    local who = ask(UnitName, "target")
    return id == REVELER or (not secret(who) and who == REVELER_NAME)
end

-- Is the Mistletoe on you? A client that cannot say counts as yes: nothing is kissed blindly.
local function underMistletoe()
    local auras = type(C_UnitAuras) == "table" and C_UnitAuras or nil
    if not auras or type(auras.GetPlayerAuraBySpellID) ~= "function" then
        return true
    end
    local aura = ask(auras.GetPlayerAuraBySpellID, MISTLETOE)
    if secret(aura) or aura ~= nil then
        return true
    end
    -- by its name too, should this realm's debuff have another number
    local called = type(C_Spell) == "table" and ask(C_Spell.GetSpellName, MISTLETOE) or nil
    if secret(called) or type(called) ~= "string" then
        return false
    end
    aura = ask(auras.GetAuraDataBySpellName, "player", called, "HARMFUL")
    return secret(aura) or aura ~= nil
end

local function kissable()
    if handsOff() or not ns.KissOn() or kissRefused or not atReveler() then
        return false
    end
    local fighting = ask(InCombatLockdown)
    if secret(fighting) or fighting then
        return false
    end
    local chat = type(C_ChatInfo) == "table" and C_ChatInfo or nil
    if not chat or type(chat.PerformEmote) ~= "function" or yes(ask(chat.InChatMessagingLockdown)) then
        return false
    end
    return not underMistletoe()
end

-- The frame that hears keys: it passes every one on, and hears none until the client confirms that
-- (the same frame as AKForeverNiceWarstomp's). Called out of combat only, see kissable().
local function hearKeys()
    if hearing then
        return
    end
    keys = keys or CreateFrame("Frame", "AKForeverFastTurninKeys", UIParent)
    local frame = keys
    if not pcall(frame.SetPropagateKeyboardInput, frame, true) or not yes(ask(frame.GetPropagateKeyboardInput, frame)) then
        return
    end
    hearing = true
    frame:SetScript("OnKeyDown", function(_, key)
        if secret(key) or type(key) ~= "string" then
            return
        end
        local now = ask(GetTime) or 0
        local before = lastDown[key]
        lastDown[key] = now
        if waitingForKey and not (before and now - before < FRESH_AFTER) then
            waitingForKey = false
            ns.Kiss(true)
        end
    end)
    frame:EnableKeyboard(true)
end

-- THE QUICK SECOND (the user, 2026-12-15: "you can get double if you kiss both revelers", "try to get a quick
-- second"). OFF UNLESS SWITCHED ON, '/akft kiss double on', which says why: warcraft.wiki.gg has it that Blizzard
-- called kissing several Revelers for several gifts an exploit (2008) and warned of account penalties. Never
-- make it the default.
-- The Mistletoe takes a moment to come, and until it is there another Reveler gives a gift too. Measured on
-- Forever, 2026-12-16: Mistletoe 1.26 to 1.46 s after the first kiss, the second kiss 0.48 to 0.83 s after it,
-- two gifts. So the KISS_GAP counts for each Reveler by itself, and targeting the other one kisses it at
-- once. The log says how fast you were and how long the Mistletoe took.
local kissedAt = {}         -- [GUID] = when that Reveler was last kissed
local firstAt               -- the first kiss of this round

function ns.DoubleOn()
    return db().kissDouble == true
end

-- May this Reveler be kissed although another one just was?
local function otherReveler(now)
    if not ns.DoubleOn() then
        return false
    end
    local at = kissedAt[ask(UnitGUID, "target") or ""]
    return not at or now - at >= KISS_GAP
end

local function noteKiss(now)
    if not ns.DoubleOn() then
        return
    end
    kissedAt[ask(UnitGUID, "target") or ""] = now
    if firstAt and now - firstAt < KISS_GAP then
        ns.Log(string.format("%s: the other one kissed %.2f s after the first", REVELER_NAME, now - firstAt))
        return
    end
    firstAt = now
    local function watch()
        local gone = (ask(GetTime) or 0) - now
        if firstAt ~= now then
            return
        elseif underMistletoe() then
            ns.Log(string.format("%s: Mistletoe %.2f s after the first kiss", REVELER_NAME, gone))
        elseif gone < KISS_GAP and type(C_Timer) == "table" then
            ask(C_Timer.After, 0.02, watch)
        end
    end
    watch()
end

-- One kiss, if there is one to give. key: this runs inside a key press.
function ns.Kiss(key)
    if not kissable() then
        return
    end
    if kisses >= KISS_TRIES then
        ns.Log(REVELER_NAME .. ": kissed " .. KISS_TRIES .. " times and no Mistletoe came - too far away?")
        return
    end
    local now = ask(GetTime) or 0
    local mine = look
    local function again(seconds)
        if type(C_Timer) == "table" then
            ask(C_Timer.After, seconds, function()
                if look == mine then
                    ns.Kiss()
                end
            end)
        end
    end
    local left = kissed and KISS_GAP - (now - kissed.at) or 0
    left = otherReveler(now) and 0 or left
    if left > 0 then
        again(left) -- (looked away and back: the last kiss may still bring it)
        return
    end
    if db().kissKey and not key then
        waitingForKey = true
        hearKeys()
        return
    end
    kisses = kisses + 1
    kissed = { at = now, key = key == true } -- (before the call: a refusal may arrive before it returns)
    ns.Log(REVELER_NAME .. ": kissed" .. (key and " (inside a key press)" or ""))
    noteKiss(now)
    C_ChatInfo.PerformEmote("KISS", nil, true) -- no name: the target, as /kiss does; true: no "not while moving" error
    again(KISS_GAP)
end

-- A new target (or a fight is over with the old one still there)
function ns.OnLook()
    look = look + 1
    kisses, waitingForKey = 0, false
    ns.Kiss()
end

-- The client refused something of ours: was it the kiss just given?
function ns.OnRefused(addon)
    if secret(addon) or addon ~= ADDON or not kissed or (ask(GetTime) or 0) - kissed.at > 1 then
        return
    end
    if kissed.key then
        kissRefused = true
        ns.Log(REVELER_NAME .. ": the client refused the kiss inside a key press too - no more this session")
        return
    end
    db().kissKey = true
    ns.Log(REVELER_NAME .. ": the client refused the kiss - from now on it goes out inside your next key press")
end

------------------------------------------------------------------------
-- Events and the slash command
------------------------------------------------------------------------
local HANDLERS = {
    GOSSIP_SHOW = function()
        ns.HideOffer() -- a new page: the question of the last one is over
        ns.OnGossip()
    end,
    GOSSIP_CONFIRM = ns.OnTalkConfirm, -- (the line's number, the question, its price)
    GOSSIP_CONFIRM_CANCEL = ns.HideOffer,
    GOSSIP_CLOSED = ns.HideOffer,
    MERCHANT_SHOW = followShop,
    MERCHANT_CLOSED = ns.HideOffer,
    QUEST_GREETING = ns.OnGreeting,
    QUEST_DETAIL = ns.OnDetail,
    QUEST_PROGRESS = ns.OnProgress,
    BAG_UPDATE_DELAYED = ns.OnBags,
    QUEST_COMPLETE = ns.OnComplete,
    QUEST_ACCEPT_CONFIRM = ns.OnConfirm, -- (name, quest title, quest id)
    PLAYER_TARGET_CHANGED = ns.OnLook,
    PLAYER_REGEN_ENABLED = ns.OnLook,
    ADDON_ACTION_BLOCKED = ns.OnRefused, -- (addon, what it called)
    ADDON_ACTION_FORBIDDEN = ns.OnRefused,
}

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
for event in pairs(HANDLERS) do
    frame:RegisterEvent(event)
end
frame:SetScript("OnEvent", function(_, event, arg, ...)
    if event == "ADDON_LOADED" then
        if arg == ADDON then
            if type(AKForeverFastTurninDB) ~= "table" then
                AKForeverFastTurninDB = {}
            end
            if type(AKForeverFastTurninDB.log) ~= "table" then
                AKForeverFastTurninDB.log = {}
            end
            followShop()
        end
        return
    end
    HANDLERS[event](arg, ...)
end)

local function status()
    if ns.Enabled() then
        print(PREFIX .. "on - repeatable quests, sealed crates and Craftsman's Writs are accepted and handed in for you. "
            .. "Hold Shift while you talk to an NPC to do it yourself.")
        print(PREFIX .. "escorts: " .. (ns.EscortsOn() and "on - an escort is started when you talk to its NPC, and joined when "
            .. "someone in your party starts one" or "off - starting and joining an escort is yours") .. ".")
        print(PREFIX .. "talk: " .. (ns.TalkOn() and "on - where an NPC has one plain thing to say and no quest waiting, it is "
            .. "said for you, page after page (never inside a dungeon or raid)" or "off - what you say to an NPC is yours") .. ".")
        print(PREFIX .. "kiss: " .. (ns.KissOn() and "on - a Winter Reveler you target gets a /kiss while you have no Mistletoe debuff"
            or "off - kissing Winter Revelers is yours")
            .. (ns.KissOn() and ns.DoubleOn() and "; a second one you target is kissed at once" or "") .. ".")
    else
        print(PREFIX .. "off - every quest window is yours.")
    end
    print(PREFIX .. GOLD .. "/akft on" .. R .. ", " .. GOLD .. "/akft off" .. R .. ", " .. GOLD .. "/akft escorts on" .. R
        .. ", " .. GOLD .. "/akft escorts off" .. R .. ", " .. GOLD .. "/akft talk on" .. R .. ", " .. GOLD .. "/akft talk off" .. R
        .. ", " .. GOLD .. "/akft kiss on" .. R .. ", " .. GOLD .. "/akft kiss off" .. R
        .. ", " .. GOLD .. "/akft always" .. R .. " (the \"are you sure\" questions accepted for you), " .. GOLD .. "/akft log" .. R
        .. " (what it did, what it left alone and why).")
end

local function showLog()
    local log = db().log
    if type(log) ~= "table" or #log == 0 then
        print(PREFIX .. "nothing yet.")
        return
    end
    for index = math.max(1, #log - 14), #log do
        local line = log[index]
        if type(line) == "table" then
            print(PREFIX .. tostring(line.at) .. " " .. tostring(line.text))
        end
    end
end

local function slash(text)
    local word, value, more = string.match(string.lower(text or ""), "^%s*(%S*)%s*(%S*)%s*(%S*)")
    if word == "on" or word == "off" then
        db().enabled = word == "on"
        status()
    elseif word == "escorts" or word == "escort" then
        if value == "on" or value == "off" then
            db().escorts = value == "on"
        end
        print(PREFIX .. "escorts: " .. (ns.EscortsOn() and "on" or "off") .. ". " .. GOLD .. "/akft escorts on" .. R .. " or "
            .. GOLD .. "off" .. R .. ".")
    elseif word == "talk" then
        if value == "on" or value == "off" then
            db().talk = value == "on"
        end
        print(PREFIX .. "talk: " .. (ns.TalkOn() and "on" or "off") .. ". " .. GOLD .. "/akft talk on" .. R .. " or "
            .. GOLD .. "off" .. R .. ".")
    elseif word == "kiss" and value == "double" then
        if more == "on" or more == "off" then
            db().kissDouble = more == "on"
        end
        print(PREFIX .. "kiss double: " .. (ns.DoubleOn() and "on - target a second Winter Reveler before the Mistletoe comes (a good "
            .. "second) and it is kissed at once, for a second gift" or "off") .. ". " .. GOLD .. "/akft kiss double on" .. R .. " or "
            .. GOLD .. "off" .. R .. ".")
        if ns.DoubleOn() then
            print(PREFIX .. "know before you use it: according to the Warcraft wiki, Blizzard once called this an exploit and "
                .. "warned of account penalties. The risk is yours.")
        end
    elseif word == "kiss" then
        if value == "on" or value == "off" then
            db().kiss = value == "on"
        end
        print(PREFIX .. "kiss: " .. (ns.KissOn() and "on" or "off") .. ". " .. GOLD .. "/akft kiss on" .. R .. " or "
            .. GOLD .. "off" .. R .. ".")
    elseif word == "always" then
        local saved = db()
        if value == "clear" then
            saved.always, saved.buys = {}, {}
            print(PREFIX .. "forgotten: every \"are you sure\" question and every purchase is yours to answer again.")
            return
        end
        local any = false
        local function head()
            if not any then
                print(PREFIX .. "accepted for you from now on (" .. GOLD .. "/akft always clear" .. R .. " forgets them):")
            end
            any = true
        end
        for _, question in pairs(type(saved.always) == "table" and saved.always or {}) do
            if type(question) == "table" then
                head()
                print(PREFIX .. "  " .. tostring(question.who) .. ": \"" .. tostring(question.text) .. "\"")
            end
        end
        for _, bought in pairs(type(saved.buys) == "table" and saved.buys or {}) do
            if type(bought) == "table" then
                head()
                print(PREFIX .. "  buying " .. tostring(bought.name))
            end
        end
        if not any then
            print(PREFIX .. "no question is accepted for you yet. When an NPC or a shop asks \"are you sure\", the button under the "
                .. "dialog, \"Accept from now on\", adds it.")
        end
    elseif word == "log" then
        showLog()
    else
        status()
    end
end

SLASH_AKFOREVERFASTTURNIN1 = "/akft"
SLASH_AKFOREVERFASTTURNIN2 = "/fastturnin"
SlashCmdList["AKFOREVERFASTTURNIN"] = slash
