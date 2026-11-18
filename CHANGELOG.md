# Changelog

## 0.2.0 (unreleased)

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
