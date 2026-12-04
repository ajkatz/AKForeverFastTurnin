# Writes Quests.lua: the quests AKForeverFastTurnin always clicks through, whatever the game says about
# them being repeatable. Run from the repo root:  python tools/gen_quests.py
#
#   * The eight "A Sealed Crate" quests - hand-written below, each with where the fact comes from.
#   * The reputation hand-ins that come again (motes, feathers, beads, Scourgestones ...) - hand-written
#     below, with how they were chosen.
#   * The Craftsman's Writ quests - read from AKForeverCrateCost's Data.lua (the folder next to this
#     repo), which its own tools/build_data.mjs writes from Wowhead's tooltips. Run this again after
#     that file is rebuilt.
#   * The escorts that are STARTED for you (never handed in) and the one that never is - hand-written
#     below, with where they come from.
import io
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
CRATECOST = os.path.join(os.path.dirname(ROOT), "AKForeverCrateCost", "Data.lua")

# quest id, the sealed crate it wants, its name, confirmed?
#   Quest ids and names: Wowhead's quest pages, read 2026-11-14 for AKForeverCrateCost
#   (tools/overrides.json there). Offered and taken back by NPC 256386 (Dokimi, The Barrens) and NPC
#   256390 (the Alliance's intake, Redridge Mountains): the installed QuestieDB, read 2026-11-16.
#   Items: QuestieDB lists the crate for four of the eight (confirmed = True). The other four follow
#   the same numbering (item = quest + 156866) and are NOT confirmed - the addon also looks for those
#   crates by name.
SEALED = [
    (91899, 248765, "Sealed Apprentice Crate", True),
    (91900, 248766, "Sealed Journeyman Crate", True),
    (91901, 248767, "Sealed Expert Crate", False),
    (91902, 248768, "Sealed Artisan Crate", False),
    (91904, 248770, "Sealed Apprentice Crate", True),
    (91905, 248771, "Sealed Journeyman Crate", True),
    (91906, 248772, "Sealed Expert Crate", False),
    (91907, 248773, "Sealed Artisan Crate", False),
    # "Crate Return": an empty Waylaid Crate with a Forged Delivery Receipt on it is a Notarized Shipping
    # Container, handed to Dokimi for 50 reputation. Quest 93862, started and ended by NPC 256386, wants
    # item 262917: the installed QuestieDB (Forever), read 2026-11-18. The Alliance's quest is not in
    # that database yet - there it is handed in for you only if the game calls it repeatable.
    (93862, 262917, "Notarized Shipping Container", True),
    # "More Unstable Magic": five Motes of Unstable Magic (item 274964) a time, for reputation, as often as
    # you have them (the user, 2026-12-03: "akfast turnin isn't working for naura tremorhoof more unstable
    # magic quest"). Quest 98476, started and ended by NPC 272633 (Nuara Tremorhoof, Mulgore, Horde);
    # quest 96602 by NPC 252085 (Archmage Celindra, Alliance): the installed QuestieDB (Forever), read
    # 2026-12-03. Five a time: ItemTree's PlayerSources (n = {274964, 5}). A fifth field = how many of the
    # item the quest wants: with fewer in the bags it is not opened.
    (98476, 274964, "Mote of Unstable Magic", True, 5),
    (96602, 274964, "Mote of Unstable Magic", True, 5),
]

# More of the kind of "More Unstable Magic" (the user, 2026-12-03: "can you scour for more?"): one thing
# brought to one NPC for reputation, as often as you have it. quest, item, its name, how many a time, what.
#   Why a list: on Forever the game's own word "repeatable" never comes (the user's saved log,
#   2026-12-02: "Feathers for Nafien (8467): left alone - not repeatable"; the same for 86747 and 96246).
#   Read 2026-12-03 from the two databases installed next to the game:
#     QuestieDB (Forever)        - which quests come again (specialFlags bit 1), who takes them, the item;
#     ItemTree's PlayerSources   - what players recorded on Forever: the item and HOW MANY a hand-in takes.
#   On the list: marked as coming again by QuestieDB, recorded on Forever with its count, wants ONE kind
#   of item that has no other use, gives reputation and takes none. 86747 and 96246 carry no mark in
#   QuestieDB: they are the follow-ons of a one-time quest at the same NPC, like the motes, and the
#   user's log shows Ekkal offering both.
#   Left OUT on purpose (say so before adding any of them):
#     - things that are also spent at a vendor: 93925 Beads for Brerufa (Deadwood Tribal Beads), 92811 /
#       92812 Economic Warfare (Carved Centaur Totems - and it costs 3750 reputation with the other
#       clan), every battleground's Marks of Honor;
#     - things with another use: 99195 / 99200 Additional Runecloth, the Darkmoon Faire's crafted goods,
#       Curgle Cranklehop's eggs;
#     - NPCs with several such quests for the SAME thing (Mangletooth's Blood Shards): the pick is yours;
#     - what no player has recorded on Forever yet (no count): the Thorium Brotherhood's, the
#       Wintersaber Trainers', Zandalar's;
#     - 8324 Still Believing (Hermit Ortell): the same texts as 8319, for no reputation.
#   8319 Encrypted Twilight Texts (Bor Wildmane, Cenarion Circle) was in that last group and is on the
#   list at the user's word (2026-12-03: "Add Twilight Texts"). No player has recorded its count; ten is
#   what the quest before it, 8318 Secret Communication, asks for on Forever ("Bring 10 Encrypted
#   Twilight Texts to Bor Wildmane", objective 20404 x 10: the user's own questcache.wdb, read
#   2026-12-03) and what 8319 has always asked for. Should Forever ask for more, the quest is opened
#   once and left (see Core.lua, "lacking").
HANDINS = [
    (8466, 21377, "Deadwood Headdress Feather", 5, "Feathers for Grazle (Timbermaw Hold)"),
    (8467, 21377, "Deadwood Headdress Feather", 5, "Feathers for Nafien (Timbermaw Hold)"),
    (8469, 21383, "Winterfall Spirit Beads", 5, "Beads for Salfa (Timbermaw Hold)"),
    (86747, 235256, "Severed Legashi Horn", 5, "Legashi Horns (Ekkal, Timbermaw Hold)"),
    (96246, 273050, "Blackmaw Pouch", 5, "Blackmaw Pouches (Ekkal, Timbermaw Hold)"),
    (93459, 258771, "Al'Aketh Cultist's Ear", 5, "More Al'Aketh Ears (Vayn Moongaze)"),
    (5402, 12840, "Minion's Scourgestone", 20, "Minion's Scourgestones (Argent Officer Pureheart)"),
    (5408, 12840, "Minion's Scourgestone", 20, "Minion's Scourgestones (Argent Officer Garush)"),
    (5510, 12840, "Minion's Scourgestone", 20, "Minion's Scourgestones (Duke Nicholas Zverenhoff)"),
    (5403, 12841, "Invader's Scourgestone", 10, "Invader's Scourgestones (Argent Officer Pureheart)"),
    (5407, 12841, "Invader's Scourgestone", 10, "Invader's Scourgestones (Argent Officer Garush)"),
    (5509, 12841, "Invader's Scourgestone", 10, "Invader's Scourgestones (Duke Nicholas Zverenhoff)"),
    (5404, 12843, "Corruptor's Scourgestone", 1, "Corruptor's Scourgestones (Argent Officer Pureheart)"),
    (5406, 12843, "Corruptor's Scourgestone", 1, "Corruptor's Scourgestones (Argent Officer Garush)"),
    (5508, 12843, "Corruptor's Scourgestone", 1, "Corruptor's Scourgestones (Duke Nicholas Zverenhoff)"),
    (3803, 11040, "Morrowgrain", 10, "Morrowgrain to Darnassus"),
    (3804, 11040, "Morrowgrain", 10, "Morrowgrain to Thunder Bluff"),
    (1878, 8483, "Wastewander Water Pouch", 5, "Water Pouch Bounty (Gadgetzan)"),
    (2881, 9259, "Troll Tribal Necklace", 5, "Troll Necklace Bounty (Wildhammer Clan)"),
    (6701, 17124, "Syndicate Emblem", 1, "Syndicate Emblems (Ravenholdt)"),
    (8319, 20404, "Encrypted Twilight Text", 10, "Encrypted Twilight Texts (Bor Wildmane, Cenarion Circle)"),
]

# Escorts: quests that begin the moment they are accepted - an NPC to walk with or to stand by - and
# that the game offers to the rest of the party when one member starts them.
#   From the installed QuestieDB, read 2026-11-16: quests flagged PARTY_ACCEPT (questFlags bit 2) whose
#   objective is an event to escort, protect, defend, rescue or lead someone. The flag alone is far wider
#   (battleground quests, Triage, stories to listen to): those are not here.
#   Left out on purpose: 4322 Jail Break! (Blackrock Depths) - a long event a group prepares for; it is
#   not started for you, but joining it when a party member starts it works like any other.
#   4121 Precarious Predicament was here until 2026-12-03: it is on the never list now (see NEVER).
ESCORTS = [
    (155, "The Defias Brotherhood"), (219, "Missing In Action"), (309, "Protecting the Shipment"),
    (435, "Escorting Erland"), (648, "Rescue OOX-17/TN!"), (660, "Hints of a New Plague?"),
    (665, "Sunken Treasure"), (667, "Death From Below"), (731, "The Absent Minded Prospector"),
    (836, "Rescue OOX-09/HL!"), (863, "The Escape"), (898, "Free From the Hold"), (938, "Mist"),
    (945, "Therylune's Escape"), (976, "Supplies to Auberdine"), (994, "Escape Through Force"),
    (995, "Escape Through Stealth"), (1144, "Willix the Importer"), (1222, "Stinky's Escape"),
    (1270, "Stinky's Escape"), (1393, "Galen's Escape"), (1440, "Return to Vahlarriel"),
    (1560, "Tooga's Quest"), (1651, "The Tome of Valor"), (2742, "Rin'ji is Trapped!"),
    (2767, "Rescue OOX-22/FE!"), (2845, "Wandering Shay"), (2904, "A Fine Mess"), (3367, "Suntara Stones"),
    (3382, "A Crew Under Fire"), (4245, "Chasing A-Me 01"),
    (4261, "Ancient Spirit"), (4491, "A Little Help From My Friends"), (4770, "Homeward Bound"),
    (4904, "Free at Last"), (4966, "Protect Kanati Greycloud"), (5203, "Rescue From Jaedenar"),
    (5321, "The Sleeper Has Awakened"), (5713, "One Shot.  One Kill."), (5821, "Bodyguard for Hire"),
    (5943, "Gizelton Caravan"), (6132, "Get Me Out of Here!"), (6482, "Freedom to Ruul"), (6523, "Protect Kaya"),
]

# Never started and never joined for you, whatever else says so (the user, 2026-11-16: "make sure this
# does not work for the escort quest inside of RFD"): accepting it sets off the fight at the idol.
#   3525 Extinguishing the Idol, Belnistrasz in Razorfen Downs (QuestieDB: zone 722, PARTY_ACCEPT).
# Grark Lorkrub, Burning Steppes (the user, 2026-12-03: "fast turn in needs to NOT work on grark larkrub -
# that is a two step turn in and everyone needs to wait"): each of the party hands in 4122 Grark Lorkrub
# to him, then takes 4121 Precarious Predicament from him - and the first one to accept that sets him
# walking, so whoever has not handed in yet is left behind. Both steps are yours: 4121 is not started
# and not joined (it was on the escort list before), and 4122 is not handed in whatever the game calls it.
NEVER = [
    (3525, "Extinguishing the Idol"),
    (4122, "Grark Lorkrub"),
    (4121, "Precarious Predicament"),
]


def writ_quests():
    text = io.open(CRATECOST, encoding="utf-8").read()
    start = text.index("writs = {")
    quests = sorted({int(n) for n in re.findall(r"quest = (\d+)", text[start:])})
    if len(quests) < 100:
        sys.exit("only %d writ quests found in %s - not writing" % (len(quests), CRATECOST))
    built = re.search(r'built = "([^"]+)"', text)
    return quests, built.group(1) if built else "?"


def main():
    quests, built = writ_quests()
    out = [
        "-- AKForeverFastTurnin - the quests that are always clicked through. Written by tools/gen_quests.py;",
        "-- do not edit (see that file for where each fact comes from).",
        "local _, ns = ...",
        "",
        "ns.Quests = {",
        "    -- [quest id] = { item = the sealed crate it wants, name = that crate's name, confirmed = the item",
        "    -- id was read from a quest database (false: it follows the numbering of the others), count = how",
        "    -- many of it the quest wants (nil: one) }. After the eight crates: \"Crate Return\" (a Notarized",
        "    -- Shipping Container: a crate with a Forged Delivery Receipt), the two \"More Unstable Magic\"",
        "    -- (five Motes of Unstable Magic a time) and the other reputation hand-ins that come again.",
        "    sealed = {",
    ]
    for quest, item, name, confirmed, *count in SEALED:
        out.append('        [%d] = { item = %d, name = "%s", confirmed = %s%s },'
                   % (quest, item, name, "true" if confirmed else "false", ", count = %d" % count[0] if count else ""))
    for quest, item, name, count, what in HANDINS:
        out.append('        [%d] = { item = %d, name = "%s", confirmed = true, count = %d }, -- %s' % (quest, item, name, count, what))
    out += [
        "    },",
        "    -- Craftsman's Writ quests (%d, from AKForeverCrateCost's data of %s)" % (len(quests), built),
        "    writs = {",
    ]
    for at in range(0, len(quests), 10):
        out.append("        " + " ".join("[%d] = true," % q for q in quests[at:at + 10]))
    out += [
        "    },",
        "    -- Escorts: started for you, handed in by you (%d)" % len(ESCORTS),
        "    escorts = {",
    ]
    for quest, name in ESCORTS:
        out.append("        [%d] = true, -- %s" % (quest, name))
    out += [
        "    },",
        "    -- Never started and never joined for you: [quest id] = its name (for a client that names the",
        "    -- quest without its number)",
        "    never = {",
    ]
    for quest, name in NEVER:
        out.append('        [%d] = "%s",' % (quest, name))
    out += ["    },", "}", ""]
    listed = [row[0] for row in SEALED] + [row[0] for row in HANDINS]
    if len(set(listed)) != len(listed) or set(listed) & set(quests):
        sys.exit("a quest is listed twice - not writing")
    if {q for q, _ in ESCORTS} & {q for q, _ in NEVER}:
        sys.exit("a quest is on both the escort list and the never list - not writing")
    io.open(os.path.join(ROOT, "Quests.lua"), "w", encoding="utf-8", newline="\n").write("\n".join(out))
    print("Quests.lua: %d sealed crate quests, %d hand-ins, %d writ quests, %d escorts, %d never" % (len(SEALED), len(HANDINS), len(quests), len(ESCORTS), len(NEVER)))


main()
