# Changelog

## 0.3.1

*The Winter Reveler kiss of 0.3.0 and the second kiss below have now been used in the game.*

- **A second Reveler, a second gift - off unless you switch it on.** With `/akft kiss double on`, a second
  Winter Reveler you target before the Mistletoe comes (about 1.3 seconds) is kissed at once and gives a
  gift too. You target both yourself.
- **Know before you use it:** according to the Warcraft wiki, Blizzard called kissing several Revelers for
  several gifts an exploit in 2008 and warned of account penalties. Whether that still holds is not known.
  The risk is yours, which is why it is off.

## 0.3.0

*Not yet checked in the game. Should the game refuse the kiss once ("Interface action failed because of an
AddOn"), later ones go out inside your next key press; `/akft log` says what happened.*

- **Winter Revelers get their kiss.** During Winter Veil, a Winter Reveler you target is given a `/kiss`
  when you have no Mistletoe debuff, for the gift that comes with it. If no Mistletoe comes (you may be
  too far away) it is tried again while you keep the target, three times at most. Not in a fight, and not
  with Shift held. `/akft kiss off` leaves the kissing to you.

## 0.2.0

*New in this release and not yet checked in the game: everything below except the Notarized Shipping
Container hand-in. `/akft log` says what was done or left alone, and why.*

- **Grark Lorkrub is left alone.** "Precarious Predicament" was started for you the moment he offered it,
  which set him walking before the rest of the party had handed in "Grark Lorkrub". It is no longer
  started or joined for you, and his hand-in is never made for you.
- **Repeatable quests are recognised.** The game does not say "repeatable" where this addon looked for it:
  "Feathers for Nafien" and its like were left alone. Now a quest counts when the game draws its blue mark
  for it - a daily or weekly frequency, or the kind "recurring" - in the NPC's list or in the quest's own
  window. That takes in daily and weekly quests.
- **"More Unstable Magic" is handed in** - five Motes of Unstable Magic a time, at Nuara Tremorhoof and at
  Archmage Celindra, for as long as the motes last. With fewer than five the quest is not opened.
- **More reputation hand-ins of that kind**, each handed in for as long as its things last and not opened
  one short: Feathers for Grazle / Nafien, Beads for Salfa, Legashi Horns, Blackmaw Pouches, More Al'Aketh
  Ears, Minion's / Invader's / Corruptor's Scourgestones, Morrowgrain to Darnassus / Thunder Bluff, Water
  Pouch Bounty, Troll Necklace Bounty, Syndicate Emblems, Encrypted Twilight Texts (ten a time, at Bor
  Wildmane). Not among them, on purpose: hand-ins of things that are also spent at a vendor (Beads for
  Brerufa, Economic Warfare, Marks of Honor) or used elsewhere (Additional Runecloth, Darkmoon Faire
  goods).
- **A repeatable hand-in you do not have the things for is opened once**, then left in the list until
  your bags change: the NPC's other quests are not hidden behind its window.
- `/akft log`: a quest whose window opened without a list is in the log too, and the saved file keeps what
  the game said about each quest that was left alone.
- **An NPC's one line is said for you.** Where an NPC's page has exactly one thing to say, plain talk,
  and no quest to pick up or hand in, the line is said - page after page, the way Velarok Windblade's
  story goes. Never inside a dungeon or raid, where one line can start a fight. A trainer's, banker's or
  flight master's line, one that casts a spell or plays a movie, and a page with more than one line are
  left alone. `/akft talk off` leaves what you say to you; Shift held does the same for one talk.
- **Notarized Shipping Containers are handed in.** An empty crate with a Forged Delivery Receipt on it goes
  to Dokimi like a sealed crate ("Crate Return", Horde; the Alliance's quest is not known yet).
- **A vendor's only line opens the shop** - Kurvelk Shadowhoof's "What are you offering?" - under the same
  rules.
- **"Are you sure you wish...?" is accepted after its own line.** When the game answers a line this addon
  said with that question, as at Kurvelk Shadowhoof, the question is accepted too. Never one that costs
  gold.
- **"Accept from now on."** A question after a line you clicked yourself is still yours, and has a button
  of that name under the dialog: pressed, that question is accepted now and every time after. `/akft
  always` lists them, `/akft always clear` forgets them.
- **Buying for a currency without the question.** A shop's "Are you sure you wish to exchange ... for the
  following item?" has the "Accept from now on" button too: pressed for an item (a Forged Delivery Receipt
  for 15 Merchant's Favor), buying that item no longer asks. Other items still ask, and nothing that also
  costs gold is ever bought for you.

## 0.1.0

- Talk to the intake NPC (Dokimi in The Barrens, or the Alliance's in Redridge) with sealed crates in your
  bags: "A Sealed Crate" is picked, accepted and handed in for you. One talk per crate: the game closes
  the window after each hand-in.
- A Craftsman's Writ is accepted when you open it and handed in when you talk to its customer.
- Any other quest the game calls repeatable is accepted and handed in the same way.
- It stops for a choice of rewards, a hand-in that costs gold, and anything that is not complete. A sealed
  crate quest is only accepted when its crate is in your bags.
- Escorts are started for you: talk to the NPC and the quest is picked and accepted (some forty-five of
  the old world's escort and stand-guard quests). When someone in your party starts one, the game's "would
  you like to as well?" is answered yes. Handing an escort in stays yours. "Extinguishing the Idol" in
  Razorfen Downs is never started and never joined; "Jail Break!" in Blackrock Depths is not started for
  you. `/akft escorts off` leaves them all to you.
- Hold Shift while talking to an NPC to do it yourself. `/akft on`, `/akft off`, `/akft log`.
