# Police Jammer 0.6.0

An iFruit phone app plus a VISE script. When you get a police incident, the jammer switches that incident's dispatch off for a random time, then back on. Cops already nearby do not answer the call either, unless one of them sees you commit a crime. Upgrades are paid from your BuckMe bank.

## Install

1. Close the game and back up your save.
2. Copy the contents of this folder's `scripts` into `scripts` in your VODKA folder. Copy everything else here into `mods/ifruit/apps/police_jammer/`. Replace older files in both places.
3. Delete any `police_jammer_bank_unknown` folder in `mods/ifruit/apps`. The folder name must be `police_jammer`.
4. Start the game, then choose Install or Enable in iFruit Store. Python 3.10+ must be on PATH.

Each story save has its own level, stats and on/off setting. To keep a level from before 0.6.0, load the save you want it on, open **Show stats** in the app and press **Use old level**. Then save the game. No config file is needed for this layout. If the phone says "Script not found in scripts", copy `config.example.json` to `config.json` and set the folder that holds the script.

## Phone buttons

- **Jammer**: on or off. Off releases police at once.
- **Upgrade**: press twice within 5 seconds to pay.
- **Refresh**: redraws the screen. Some host versions only redraw on the next button press.

| Level | Jam | Upgrade to next |
| --- | --- | --- |
| 1 | 5-15 s | $7,500 |
| 2 | 7-25 s | $25,000 |
| 3 | 9-40 s | $75,000 |
| 4 | 11-60 s | $225,000 |
| 5 | 13-90 s | $650,000 |
| 6 | 15-120 s | |

## Good to know

- Settings near the top of the script: `NEARBY_COPS_IGNORE_CALL = false` lets nearby cops answer jammed calls. `EYEWITNESS_COPS_RESPOND = false` makes them ignore you even when they see the crime.
- Once one cop sees a crime, every cop nearby can react until that jam ends. New units are still not sent.
- Cal's messages are pop-up cards, not texts stored in the Messages app. Each type has several lines, and all of them are used before one repeats. Edit the `CAL_UP`, `CAL_DOWN`, `CAL_PAID` and `CAL_MAXED` lists in the script to change or add lines. `%d` is where the number goes. Replace `cal.png` with any square PNG up to 512 px to change the picture.
- The level is stored inside the story save. It becomes permanent the next time the game saves, autosaves included, together with the money you paid. Loading an older save brings back the level and money from that point.
- Starting a New Game does not count as loading a save, so it can begin with the level of the save that was loaded before it.
- The log line "dispatch back on" means the game accepted the calls. It does not prove when a police car arrived.
