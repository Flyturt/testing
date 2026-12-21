# Burner 0.3.3

Sell what's in your stash bag to street clients, in person. An iFruit phone app plus a VISE script for single-player GTA VI.

## Install

1. Close the game and **back up your save**.
2. Extract the ZIP into your VODKA folder (the one that holds `scripts` and `mods`).
3. Start the game, then choose Install in iFruit Store. Three apps fit on the home screen, so disable one if it is full. Needs Python 3.10+ on PATH, VISE 0.6.0+ and the iFruit host with layout v2.

## Play

1. Carry a stash bag with drugs in it, or stand next to it, or have it in the car you just left.
2. Open Burner and press **Load bag**. The drugs leave the bag and become street units; the bag and everything else in it stays with you. If the game refuses to give them up, the button turns into **Ditch bag**: press it twice to destroy the bag **and everything else in it**.
3. With more than one drug in stock, people also ask for mixes, such as 3 Cocaine and 2 Ecstasy. You need all of it to sell.
4. **Open for business** to get texts, or **Post up here** so people walk up to you, often somebody already on the street. Posting up is faster and hotter.
5. On **Orders**, accept a text. The map gets a waypoint. Go there and **stand still for about 4 seconds**: only then do they show up, on foot or by car, from behind you.
6. Choose with the button shown on the game's prompt, or keys **1 to 4**: **Sell**, **Ask for more**, **Size them up**, **Walk away**.

| Client | What happens |
| --- | --- |
| Pays | Straight deal. Trust goes up, and trusted clients cause less trouble |
| Lowballs | Offers little. Keep asking for more |
| Shorts you | Pays less than agreed, unless you sized them up first |
| Robs you | Snatches it or demands it. Knock them out or kill them and walk up to get it back, or refuse and maybe fight |
| Undercover | You lose the goods and get 2 or 3 stars. They run after you and grab you; shove them and they fight back. Getting arrested or killed costs half your stock |

Tells: offers that are too good, odd wording, and agreeing to any price. Regulars also pay well, so one tell alone proves nothing.

**Some come by car.** Nearly half of the people who text you drive over. Burner tells you which car to look for. They get out and walk to you, or stay at the wheel: then walk up to the window. Afterwards they drive off. With no road near you, or if anything goes wrong with the car, they come on foot. `ARRIVE_STILL_S`, `CAR_CHANCE` and `CAR_STAY` at the top of `burner.luau` change this.

**Deals go different ways.** Besides the usual one:

| What they do | What you can do |
| --- | --- |
| Are in a hurry | Pay more, but you have about 10 seconds |
| Want a taste | Give one away and they usually pay more, sometimes they just leave with it. Or refuse |
| Offer half cash, half other drugs | Worth more in total. Take it, or insist on cash |
| Want to walk first | Stay close until they stop and they pay more. Or insist on doing it right here. Robbers like this one |
| Want something else too | After a good deal, sell them more or leave it |

All kinds of people do all of these. `DEAL_SCENES` and `MORE_CHANCE` change how often; 0 turns them off.

**Animations.** You hand the drugs over and they take them, then they pay from a pocket and you pocket the cash. Short payers who give in pay the same way, or reluctantly if you scared them. Aim a gun at one and their hands go up. `ANIMATIONS = false` turns them off.

**Rivals.** Anybody who robs you, gets beaten by you or turns out to be a cop can come back for you. Their temper decides how: hotheads attack with a friend, schemers set you up with a fake order, cowards send texts, pay you off or try their luck once. Every win over you raises them a rank, up to 5: from rank 3 they carry a gun and get a street name, and higher ranks bring more friends. Beat one three times and they want peace or one last fight. Most you kill stay dead, but not all. At most 6 are after you at once, one turns up in person about every 15 minutes while you deal, and never when you are closed, wanted or on a mission. The **Rivals** page shows who hates you most. The `RIVAL` settings at the top of `burner.luau` change all of it; `RIVALS = false` turns it off. People you crossed in 0.2 can become rivals too. Going back to 0.2.x after this forgets anybody who is a rival.

**When somebody pays too little.** You get choices: **Ask for the rest**, **Intimidate** (always Square), **Let it go**, and after asking, **Take some back**. Pointing a gun at them or shoving them works without pressing anything, a gun best of all. Most have the rest on them; some have only part of it or nothing, and then you get goods back instead. They may also run or swing at you. Knock them down and walk up to take what they owe. Letting it go earns trust.

**Offer drugs to anybody.** With stock loaded, walk up to somebody on foot, hold **L2** and press **Triangle**. It works whether or not you are open. About half are interested and start a deal on the spot, the rest say no, and some of those panic and bring heat. Anybody you stop can still turn out to be a robber or a cop. Not for police, soldiers, mission characters, people in cars, or while you are wanted, on a mission or have a gun out. `OFFER_YES` and `OFFER_SCARED` at the top of `burner.luau` change the odds.

**Drop bag (beta).** The last page leaves part of your stock in a backpack on the ground in front of you. Pick a drug, set how much with **Amount** and press **Drop**. Each stash has its own pink dot on the map, named after what is in it, until you pick it up; your waypoint is never touched. Walk back to it and press **Triangle** to take everything. Up to 5 stashes, kept inside each story save, and safe when you get robbed or busted. They only exist in Burner: the game itself doesn't know there are drugs in the bag. If something doesn't show up, look for lines with `stash:` in `vise.log`.

**Everybody is made up as you go.** Each new customer gets a name, a look, favourite drugs, a budget, a way of talking and a temper of their own. Sell to them and they become a contact under **Clients**, remember what happened last time and may bring it up. Contacts you ignore for a long time drift off. Once you have regulars, strangers are the risky ones, but somebody who paid the first time can still turn out to be shady.

Heat rises with every deal and brings more undercovers. It falls over time, faster when closed, or pay on the **Record** page. Prices move: each product can be in demand or out of favour. Once a contact reaches 35% trust you can text them first from **Clients**.

## Good to know

- Stock, heat and level are stored in each story save and become permanent the next time the game saves.
- People are stored in `scripts/.data/burner.json`, separately for each playthrough. They remember through reloads: if you load an older save, your stock goes back but your customers still know what you did. Back this file up together with your save. If it runs out of room, the playthrough you left longest ago goes first.
- Customers come back with the same face and clothes. Burner copies how they look and puts it back on when they return, and writes `look:` lines to `vise.log`. This has not been confirmed in the real game yet. If it causes trouble, set `SAME_LOOKS = false` near the top of `scripts/burner.luau`.
- Updating from 0.1: clients you had dealt with are kept, with their trust.
- Texts and spoken lines stay on screen for 4 seconds, notes and cash notices for 3. `MESSAGE_S`, `NOTE_S` and `CASH_S` at the top of `burner.luau` change that.
- Every cash payment shows a short notice. `CASH_NOTICE = false` turns it off.
- Burner only takes drugs out of the bag you are wearing, never out of a stash. Drugs in the car or in a bag on the ground are counted instead. When the game refuses to give them up, Burner counts the bag once and offers **Ditch bag**. If you keep the bag, don't also sell it to a fence.
- **Buy from plug** on the Stock page sells you stock for cash. Set `PLUG_ENABLED = false` near the top of `scripts/burner.luau` to remove it. Prices, odds and waiting times are there too. `GAME_PROMPTS = false` uses Burner's own menu instead of the game's prompts: tap Cross to move, hold Cross to pick.
- The phone can show an old screen until you press another button. The result of every action also appears on the main screen.
- After each deal, Burner writes a `deal speed` line to `vise.log`: frame rate with and without the prompts, and how much of it the script used.
- Burner writes a `bag scan` line to `vise.log` whenever what it sees changes, showing where it looked and what it found.

Meeting spots come from [gta6-runtime-hashes](https://github.com/shyncf-source/gta6-runtime-hashes).
