# Burner 0.1.12

Sell what's in your stash bag to street clients, in person. An iFruit phone app plus a VISE script for single-player GTA VI.

## Install

1. Close the game and **back up your save**.
2. Copy the contents of this folder's `scripts` into `scripts` in your VODKA folder. Copy everything else here into `mods/ifruit/apps/burner/`. Replace older files in both places together: the app and the script must be the same version.
3. Start the game, then choose Install in iFruit Store. Three apps fit on the home screen, so disable one if it is full. Needs Python 3.10+ on PATH, VISE 0.6.0+ and the iFruit host with layout v2.

## Play

1. Carry a stash bag with drugs in it, or stand next to it, or have it in the car you just left.
2. Open Burner and press **Load bag**. They become street units. If the game leaves them in the bag too, the button turns into **Ditch bag**: press it twice to destroy the bag **and everything else in it**.
3. With more than one drug in stock, people also ask for mixes, such as 3 Cocaine and 2 Ecstasy. You need all of it to sell.
4. **Open for business** to get texts, or **Post up here** so people walk up to you. Posting up is faster and hotter.
5. On **Orders**, accept a text. The map gets a waypoint. Slow down near the waypoint: the client gets a blip and walks over to you. Stop and let them come.
6. Choose with the button shown on the game's prompt, or keys **1 to 4**: **Sell**, **Ask for more**, **Size them up**, **Walk away**.

| Client | What happens |
| --- | --- |
| Pays | Straight deal. Trust goes up, and trusted clients cause less trouble |
| Lowballs | Offers little. Keep asking for more |
| Shorts you | Pays less than agreed, unless you sized them up first |
| Robs you | Snatches it or demands it. Knock them out or kill them and walk up to get it back, or refuse and maybe fight |
| Undercover | You lose the goods and get 2 or 3 stars. Getting arrested or killed costs half your stock |

Tells: offers that are too good, odd wording, and agreeing to any price. Regulars also pay well, so one tell alone proves nothing.

Heat rises with every deal and brings more undercovers. It falls over time, faster when closed, or pay on the **Record** page. Prices move: each product can be in demand or out of favour. Once a client reaches 35% trust you can text them first from **Clients**.

## Good to know

- Stock, clients, heat and level are stored in each story save and become permanent the next time the game saves.
- The game has no tested way for mods to take items out of a bag. If it refuses, Burner counts the bag once and offers **Ditch bag**. If you keep the bag, don't also sell it to a fence.
- **Buy from plug** on the Stock page sells you stock for cash. Set `PLUG_ENABLED = false` near the top of `scripts/burner.luau` to remove it. Prices, odds and waiting times are there too. `GAME_PROMPTS = false` uses Burner's own menu instead of the game's prompts: tap Cross to move, hold Cross to pick.
- The phone can show an old screen until you press another button. The result of every action also appears on the main screen.
- After each deal, Burner writes a `deal speed` line to `vise.log`: frame rate with and without the prompts, and how much of it the script used.
- Burner writes a `bag scan` line to `vise.log` whenever what it sees changes, showing where it looked and what it found.

Meeting spots come from [gta6-runtime-hashes](https://github.com/shyncf-source/gta6-runtime-hashes).
