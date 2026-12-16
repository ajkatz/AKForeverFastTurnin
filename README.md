# AKForeverFastTurnin

World of Warcraft: Forever. The clicks of a repeatable hand-in, made for you.

Talk to Dokimi with a sealed crate in your bags and it is handed in: no quest list, no Accept, no
Continue, no Complete Quest. One talk per crate - the game closes the NPC's window after each hand-in, and
an addon cannot talk to an NPC for you.

## What it clicks through

- **Sealed crates.** The eight "A Sealed Crate" quests at the intake NPC (Dokimi west of the Crossroads, or
  the Alliance's in Redridge Mountains). A crate's quest is only accepted when that crate is in your bags,
  so your quest log is never filled with crates you do not have.
- **Notarized Shipping Containers** - an empty crate with a Forged Delivery Receipt on it - are handed to
  Dokimi the same way ("Crate Return"). The Alliance's quest for it is not known yet.
- **Craftsman's Writs.** Accepted when you open the writ, handed in when you talk to its customer.
- **"More Unstable Magic"** - five Motes of Unstable Magic a time, at Nuara Tremorhoof (Horde) or Archmage
  Celindra (Alliance). Only opened with five motes in your bags.
- **Other reputation hand-ins that come again**, each opened only with enough in your bags: Timbermaw
  feathers and beads (Grazle, Nafien, Salfa), Ekkal's Legashi Horns and Blackmaw Pouches, More Al'Aketh
  Ears, the Argent Dawn's Scourgestones, Morrowgrain, Water Pouch Bounty, Troll Necklace Bounty,
  Syndicate Emblems and Encrypted Twilight Texts (Bor Wildmane). Left to you on purpose: hand-ins of things you can also spend at a vendor (Beads for
  Brerufa, Economic Warfare, Marks of Honor) or use elsewhere (Runecloth, Darkmoon Faire goods).
- **Any quest the game marks as coming again**, at any NPC: the ones with the blue mark in the NPC's list -
  repeatable, daily and weekly quests. One you do not have the things for is opened once, then left in the
  list until your bags change, so the NPC's other quests stay in reach.

Every other quest is left alone, every step of it.

## Escorts

- **Started for you.** Talk to an escort's NPC - Corporal Keeshan, the OOX robots, Willix, Tooga and some
  forty more (the list is in `Quests.lua`) - and the quest is picked and accepted, so the walk begins.
  Quests where you stand by someone while they are attacked count as well.
- **Joined for you.** When someone in your party starts one, the game's "would you like to as well?" is
  answered yes, so you are not left without the quest while the NPC walks off.
- **Handed in by you.** An escort's reward is never taken for you.
- **Never in Razorfen Downs.** "Extinguishing the Idol" is not started and not joined: accepting it sets
  off the fight at the idol. "Jail Break!" in Blackrock Depths is not started for you either (joining it
  works).
- **Never at Grark Lorkrub.** Everyone in the party hands in "Grark Lorkrub" and then takes "Precarious
  Predicament" from him, and the first to accept sets him walking. Both steps are left to you, so the
  group can wait for each other.
- `/akft escorts off` leaves every escort to you.

## Talk

- **The one thing to say is said for you.** Where an NPC's page has exactly one line, plain talk (the
  speech bubble), and no quest to pick up or hand in, the line is said - page after page, the way
  Velarok Windblade's story goes. A page with two lines, a quest, or nothing left to say is yours.
- **A vendor's only line opens the shop** the same way (Kurvelk Shadowhoof's "What are you offering?").
- **Nothing else.** A trainer's, banker's, innkeeper's or flight master's line, one that casts a spell or
  plays a movie, and one that cannot be said right now are left alone.
- **Never inside a dungeon or raid**, where one line can start a fight or an event.
- Lines that lead round in a circle are each said once.
- **"Are you sure you wish...?"** When the game answers a line this addon said with that question, it is
  accepted too - what the dialog's Accept button does. Never one that costs gold.
- **"Accept from now on".** A question after a line you clicked yourself stays yours, with a button of
  that name under the dialog: press it and that question is accepted now and every time after, whoever
  clicks the line. `/akft always` lists these, `/akft always clear` forgets them.
- `/akft talk off` leaves what you say, and every such question, to you.

## Buying for a currency

- **"Are you sure you wish to exchange ... for the following item?"** - what a shop asks before it takes
  Merchant's Favor or another currency - gets the same **"Accept from now on"** button. Press it for an item
  (a Forged Delivery Receipt, say) and buying that item never asks again; every other item still does.
- Never an item that also costs gold, and never the "this purchase is not refundable" question.
- `/akft always` lists the items, `/akft always clear` forgets them. Shift held leaves the dialog to you.

## Winter Veil

- **Winter Revelers get their kiss.** Target a Winter Reveler while you have no Mistletoe debuff and the
  `/kiss` is given for you. If no Mistletoe comes (you may be too far away) it is tried again while you
  keep the target, three times at most. Not in a fight, and not with Shift held.
- `/akft kiss off` leaves the kissing to you.
- **Off unless you switch it on:** with `/akft kiss double on`, a second Reveler you target before the
  Mistletoe comes (about 1.3 seconds) is kissed at once and gives a gift too. You target both yourself.
  Know before you use it: according to the Warcraft wiki, Blizzard called this an exploit in 2008 and warned
  of account penalties. Whether that still holds is not known. The risk is yours.

## Where it stops

- **Shift held** while you talk to the NPC: nothing is clicked.
- A **choice of rewards**: yours to make.
- A hand-in that **costs gold**.
- Anything that is **not complete** yet.
- A window that comes back without anything having happened (a full quest log, say) is tried once.

## Commands

| | |
|---|---|
| `/akft` | whether it is on, and the commands |
| `/akft off`, `/akft on` | switch it; kept between sessions |
| `/akft escorts off`, `/akft escorts on` | starting and joining escorts; kept between sessions |
| `/akft talk off`, `/akft talk on` | saying an NPC's one line; kept between sessions |
| `/akft kiss off`, `/akft kiss on` | kissing Winter Revelers; kept between sessions |
| `/akft kiss double on`, `/akft kiss double off` | kissing a second Reveler at once (off at first; read the warning above); kept between sessions |
| `/akft always`, `/akft always clear` | the "are you sure" questions accepted for you; forget them |
| `/akft log` | what it did, what it left alone, and why |

## What is not known yet

- Whether the game calls the sealed crate and writ quests repeatable. It does not have to: those are on a
  list of their own (`Quests.lua`).
- Whether Forever draws every plain talk line with the old speech bubble (picture 132053). A line that is
  left alone because of its picture is in `/akft log` with the picture's number.
- Whether the client always lets an addon kiss without a key press. So far it has. If it refuses (one
  "Interface action failed" message), later kisses go out inside your next key press; `/akft log` says so.
- The item numbers of the Expert and Artisan sealed crates follow the numbering of the others and are not
  confirmed; those crates are found by their English name as well.

## Data

`Quests.lua` is written by `python tools/gen_quests.py`: the sealed crate quests are listed there with
their sources, the writ quests come from AKForeverCrateCost's `Data.lua` (the folder next to this one),
the escorts and the one that is never started are listed by hand with theirs.

## Tests

`lua tests/run.lua`
