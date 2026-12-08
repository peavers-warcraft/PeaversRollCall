# PeaversRollCall

[![AddonSentry](https://addonsentry.io/api/public/repos/peavers-warcraft/PeaversRollCall/badge.svg)](https://addonsentry.io/dashboard/peavers-warcraft/PeaversRollCall)

Loot drops, everybody rolls, and the chat frame fills with lines you have to read backwards to find out who won. This puts every roll on a page of a ledger instead: players down the side, Need, Greed and Pass across the top, and each roll written into its square as it lands. You can see who is ahead while the roll is open, and who won the moment it is called.

![A party rolling on two items. Each player's roll is written into the Need, Greed or Pass column of their row, a gold band follows the leader, and a wax seal marks the winner.](https://raw.githubusercontent.com/peavers-warcraft/PeaversRollCall/master/.github/images/party.gif)

Works in a party and in a raid, on retail, WoW Forever, Classic Era, Anniversary and Mists.

**No bundled libraries. One animation driver for the whole board, and it stops when nothing is moving.**

## Reading a leaf

Each drop the group rolls on is one leaf of the ledger.

The heading has the item and, under it, how many players have answered. The number in the corner and the line beneath it run down with the roll timer.

Every player has a row and every choice a column. A roll is written where the two meet, and a pass is a dash. A gold band sits under whoever is ahead, and moves when somebody beats them.

When the roll is called the band brightens, the winning number is ringed in red, a wax seal comes down in the corner, and the heading says who won and with what. Everyone else fades back. A few seconds later the leaf fades away; how many seconds is yours to set.

Need and Greed are always there. Off-spec, Transmog and Disenchant get a column only once somebody picks them, so a leaf is never wider than the roll needs.

## In a raid

Forty rows would be a wall, and most of them would be passes. A raid's leaf lists only the players who want the item, best claim first, and counts everybody else underneath: how many passed, and how many have still to answer. Rows arrive as players roll and move up or down as the order changes. Hover the leaf for the names behind the counts.

![A raid of twenty rolling on one item. Only the players who want it get a row, sorted best claim first, with the passes counted in the footer.](https://raw.githubusercontent.com/peavers-warcraft/PeaversRollCall/master/.github/images/raid.gif)

When a boss drops several items at once, the first two leaves are open and the rest wait folded to their headings, still counting down. Each opens as the ones ahead of it are settled, and gets its full time on screen from then.

## Where the rolls come from

On retail and WoW Forever the game's own loot history reports every player's choice and roll as it happens, so that is what is shown.

Classic Era, Anniversary and Mists have no loot history. There the addon reads the loot channel, using the client's own message formats, so it works in every language the game does. Those clients say what each player chose straight away but hold the numbers back until the roll closes. So a choice is marked with a dot, and when the roll closes the numbers are written in one after another before the winner is sealed.

## Features

<!-- peavers:features -->
- Every drop the group rolls on is a leaf of a parchment ledger: players down the side, Need, Greed and Pass across the top, and each roll inked into its square as it lands
- A gold band follows whoever is ahead while the roll is open, so you can see who is winning before it is called
- When it is called the winning number is ringed in red, a wax seal comes down on the page, and the heading says who won and with what
- A finished roll fades after 5 seconds, or however long you set; kept 8 seconds or longer, it first folds down to its heading
- A raid's leaf lists only the players who want the item, best claim first, and counts the passes underneath
- Off-spec, Transmog and Disenchant columns appear only when somebody chooses them
- When a boss drops several items, the first few leaves are open and the others wait folded, still counting down
- Works on retail and WoW Forever through the game's loot history, and on Classic Era, Anniversary and Mists by reading the loot channel in the client's own language
- A test mode that plays a party or a raid roll on the real board, so you can see it and place it without a group
- Positioned and configured in Blizzard's Edit Mode, or dragged with `/prc unlock`
<!-- /peavers:features -->

## Usage

<!-- peavers:usage -->
Nothing to set up. Join a group, and the next time loot is rolled for, its leaf appears.

To see it without a group, type `/prc test` for a party rolling on two items, or `/prc test raid` for a raid of twenty rolling on one.

To move or change it, press Escape, choose Edit Mode, and select the board. Sample drops are shown while you do, so every setting can be judged on the thing it changes. The dialog has the scale, how many seconds a finished roll stays, and which way drops stack; the buttons beside it open the rest. On clients without Edit Mode, `/prc unlock` shows the same sample drops to drag, and `/prc lock` finishes.

A leaf under the pointer does not fade. Hover the item's icon for its tooltip, and shift-click it to link the item in chat.

### Slash Commands

- `/prc` - Open settings
- `/prc test` - Play a party rolling on two items
- `/prc test raid` - Play a raid of twenty rolling on one item
- `/prc test retail` - The same rolls with Off-spec and Transmog columns
- `/prc test classic` - The same rolls with the numbers shown at the end, as Classic reports them
- `/prc recall` - Bring back the drops that just faded
- `/prc unlock` - Show sample drops so the board can be dragged
- `/prc lock` - Finish positioning
- `/prc clear` - Take every drop off the board
- `/prc reset` - Restore every setting to its default
<!-- /peavers:usage -->

## Installation

### Recommended: PeaversUpdater

Download and install [PeaversUpdater](https://github.com/peavers-warcraft/PeaversUpdater/releases/latest), the desktop updater for the whole Peavers collection. It installs PeaversRollCall together with its required dependencies and delivers updates before they reach CurseForge.

### Alternative: CurseForge

1. Download from [CurseForge](https://www.curseforge.com/wow/addons/peaversrollcall)
2. Ensure [PeaversCommons](https://www.curseforge.com/wow/addons/peaverscommons) is also installed
3. Ensure [PeaversConfig](https://www.curseforge.com/wow/addons/peaversconfig) is also installed
4. Enable the addon on the character selection screen

## Credits

The ledger is set in IM Fell English by Igino Marini, used under the SIL Open Font License. The licence is in `src/Media/Fonts/OFL.txt`.

---

*Part of the [Peavers](https://peavers.io) addon collection · [Report an issue](https://github.com/peavers-warcraft/PeaversRollCall/issues) · [Support development on Patreon](https://www.patreon.com/Peavers)*
