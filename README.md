# Frontier MOO Soundpack (MUSHclient)

Sounds for Frontier MOO at **adultlife.chrisduffley.com, port 4000**.

## For players

Easiest: download and run the installer, [MUSHclient-Setup.exe](https://github.com/jlvp1998/frontier-soundpack/releases/download/mushclient/MUSHclient-Setup.exe).
It installs into a folder called Starfall Frontier MUSHclient in your user folder, makes a Start menu shortcut called Starfall Frontier (MUSHclient), and downloads the game sounds at the end.

Or the zip:

1. Download the pack: [frontier-soundpack.zip](https://github.com/jlvp1998/frontier-soundpack/releases/download/v1.0/frontier-soundpack.zip).
2. Unzip it somewhere, like your Documents folder. You get a folder called Frontier Soundpack.
3. Open `MUSHclient.exe` in that folder. The game opens and connects by itself.

When you connect, the pack checks for new sounds. If there are some, it tells you. Type **spupdate** to get them.
You can also close MUSHclient and run `updater\update.bat`.

MUSHclient itself checks for a new version when it starts and asks if you want it. Type **mushcheck** to check, or **mushupdate** to update the program (it closes, installs the new version in the same folder and starts again). Help menu, Check for Updates does the same.

Soundpack commands: `sphelp`, `spvol <0-100>`, `ambvol <0-100>`, `spmute`, `spcheck`, `spupdate`.

## For OpenMUD players

OpenMUD 1.0.2 and newer has Frontier support built in. Connect to adultlife.chrisduffley.com port 4000 and type **spupdate** once. OpenMUD downloads just the sounds (not the MUSHclient files) into Documents\OpenMud\frontier, and later only what changed. Same commands and hotkeys as here: F2 sound settings, sphelp, spcheck, spupdate.

## For people helping with the pack

You need to be added to this repository first (ask jlvp1998).

- Sounds go in `worlds/frontier/sounds/`.
- `worlds/frontier/soundmap.lua` says which file plays for each game sound, for example
  `["ship/launch"] = "ships/launch.ogg",`. A list like `{"a.ogg", "b.ogg"}` picks one at random.
  If a sound isn't in the map, the pack looks for `sounds/<name>.ogg` (or .wav or .mp3).
- The full list of sound names the game sends is in `worlds/frontier/sounds/SOUND LIST.txt`.
- Triggers and commands are in `worlds/plugins/frontier_soundpack.xml`. The code is in `worlds/frontier/frontier.lua`.

Upload your changes (with GitHub Desktop, git, or the GitHub website). Write a short note about what you changed, because players see that note when they update.
Players get your changes the next time they connect and type spupdate. You don't need to change any version number.

Files the updater never replaces once a player has them: `worlds/world.MCL` and `mushclient_prefs.sqlite`.
