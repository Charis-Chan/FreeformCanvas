# Freeform Canvas

A 2D platform fighter for one or two players, made in Odin with raylib.
Knock your opponent off the stage, chain hits into combos, and use each
fighter's gimmick: Lucy's hits can **stun** (freeze) the opponent, David's
can **slow** them down.

![Screenshot](store/screenshots/screenshot_1.png)

## Playing the release (Windows)

1. Download `FreeformCanvas.zip` from the repository's **Releases** page.
2. Unzip it. Keep the `assets` and `data` folders next to
   `FreeformCanvas.exe`; the game loads its files from them.
3. Run `FreeformCanvas.exe`.

## Goal

Every hit adds to your opponent's **damage %**, and the higher it is, the
further your hits send them. Knock them past the edge of the screen to take a
**stock** (life). Each player has 3. Last fighter standing wins.

## Modes

Pick on the title screen with **W / S** and **Enter**:

- **VS CPU**: you against the computer, at a level from 1 (easiest) to 10.
- **VERSUS**: two players on one keyboard.
- **CPU VS CPU**: watch two computer players fight.
- **CONTROLS**: every key, in game.

On character select, **A / D** changes your fighter, **P** or **Enter** locks
it in, and **O** unlocks it (player 2 in VERSUS: arrows, **Comma**, **M**).
With a CPU, player 1 picks its fighter too, and **W / S** sets its level.

## Controls

| Action | Player 1 | Player 2 |
|---|---|---|
| Move | A / D | Left / Right arrow |
| Aim up / down | W / S | Up / Down arrow |
| Jump (tap: short hop, hold: full jump, again in the air: double jump) | Space | Right Shift |
| Dash (in the air: any of 8 directions, once per jump) | Left Shift | Right Ctrl |
| Attack | P | , (comma) |
| Special | O | M |
| Strong | I | . (period) |
| Shield (hold, on the ground) | [ | / (slash) |
| Pause | Esc | Esc |

**Attacks:** Attack on the ground is a quick jab; in the air it's an aerial
in the direction you aim (forward, up, or down). Strong on the ground is a
slow, hard-hitting side strong, your best way to knock someone off. Special
is each character's neutral special.

**Combos:** a jab that hits can be cancelled into neutral special or side
strong, and any attack that hits can be cancelled into a dash. While you're
being hit, hold a direction to bend your launch (DI).

**Esc** pauses a match, goes back from menus, and quits from the title
screen.

The full guide (movement tech, shield, stun and slow rules, combo limits) is
in [docs/dev/controls.md](docs/dev/controls.md).

## Building from source

You need the [Odin compiler](https://odin-lang.org/docs/install/). raylib
comes with Odin, so there is nothing else to install. Tested with Odin
dev-2026-09.

Run the game from the repository folder:

```
cd FreeformCanvas
odin run src
```

Build the Windows release zip (`release\FreeformCanvas.zip`):

```
build_release.bat
```

**F2** shows hitboxes and the CPU's state, and **F5** reloads the files in
`data/` while the game runs, for tuning.

## Where things are

```
src/          the game (Odin + raylib)
assets/       art, sounds, font
data/         tuning: rules, characters, stage, CPU levels
docs/         gdd.md, postmortem.md, architecture.md, playtest_notes.md
docs/dev/     development guides: controls, CPU, collision, openers,
              sprite spec, scope and change log
store/        trailer, screenshots, store page
ATTRIBUTION.md  AI use and third-party assets
```

## Credits

Made by Charis Chan for CSCI 4160U. Art, sounds, fonts and AI use are
listed in [ATTRIBUTION.md](ATTRIBUTION.md).
