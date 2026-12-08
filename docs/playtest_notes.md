# Playtest Notes

Each finding, what changed because of it (before → after), and the commit
where the change is. The original notes from the two playtests are kept word
for word under each one. All values are in `data/` (60 ticks = 1 second).

## Playtest 1

> - What surprised me?
>     - strong attack was too good, too much knockback and damage
> - Planned changes:
>     - Make heavy attacks less OP
>     - Add some sort of stun effect (maybe per-character effects)
>     - Give the AI some dynamic movement; currently it's a bit of a timing game
> - What to keep:
>     - Make the AI slightly worse at timing attacks when you are above it (it hits everything if you jump over it)
>         - intentional but maybe give it levels for cpu difficulty

### Side strong was too strong

Side strong, both characters (`bddc99e`, Nov 26):

| Value | Before | After |
|---|---|---|
| Damage | 14 | 12 |
| Base knockback | 7 | 5 |
| Knockback growth | 16 | 10 |
| Kills from centre stage at | 55–60% | 135–160% |

**Result:** a kill move you have to set up, not one that ends a stock from
55%.

### Per-character effects (openers)

Built Stun (Lucy) and Slow (David) (`ab73ced`, Nov 26). There was no effect
before, so these are the starting values, tuned since:

| Value | Value now |
|---|---|
| Stun freeze | 60 ticks (1 s) |
| Stuns per combo | at most 5 |
| Stun cooldown | 60 ticks (1 s) |
| Slow | half speed for 300 ticks (5 s) |
| Slow cooldown | 180 ticks (3 s) |

### The CPU felt like a timing game

It was one CPU with fixed values. Now there are 10 levels and three new
states: Space waits outside your reach, Block shields, and Punish hits you
after a miss (`cdf379d`, Dec 1).

| Value (`data/cpu.json`) | Before (one level) | After, level 1 → level 10 |
|---|---|---|
| Reaction time | 12 ticks | 28 → 2 ticks |
| Aggression | 0.6 | 0.3 → 0.75 |
| Retreat time | 30 ticks | 50 → 18 ticks |
| Shield chance | none (couldn't shield) | 0 → 1 |
| Punish chance | none | 0 → 1 |
| Spacing chance | none | 0 → 0.8 |

### Kept: the CPU hitting you when you jump over it

Kept, but now it depends on the level. At level 1 it reacts 28 ticks late,
so jumping over it works. At level 10 it reacts in 2 ticks, so it doesn't.

## Playtest 2

> - What surprised me?
>     - recovery was still very weak
>     - controls md file clunky to read outside of game
> - Planned changes:
>     - Fix recovery (make double jumps more practical perhaps?)
>     - Maybe fill in more moves (get art and code to fill in if burned out on spriting)
> - What to keep:
>     - options to recover (dash and double jump)

### Recovery was too weak

| Change | Before | After | Commit |
|---|---|---|---|
| Lucy double jump speed | 11 | 13 | `bddc99e`, Nov 26 |
| David double jump speed | 11 | 15 (he falls faster) | `bddc99e`, Nov 26 |
| Double jump while holding a direction | keeps your old drift | goes that way at full air speed | `bddc99e`, Nov 26 |
| Lucy air speed | 5.5 | 6 | `24803e2`, Nov 30 |
| David air speed | 3.5 | 4.5 | `24803e2`, Nov 30 |
| Air dash directions | sideways only | 8 directions | `24803e2`, Nov 30 |
| Getting hit | double jump and air dash stay used | both come back (`refresh_on_hit`) | `9999cb3`, Dec 1 |

**Kept:** both ways to recover, the dash and the double jump. Both got
stronger.

### The controls file was clunky outside the game

Added an in-game controls screen (CONTROLS on the title screen and the
pause menu), with each player's keys as key caps (`fb1353f`, Dec 1).

### More moves

All attacks now have art: 29 sprite sheets made with Claude Code from my
sprites (see `ATTRIBUTION.md`). Added down aerial, David's travelling
neutral special, and his forward air spike.

## Later findings (Dec 1)

These came up after the two playtests above (recorded in
`docs/dev/scope.md`).

| Finding | Change | Before | After | Commit |
|---|---|---|---|---|
| Lucy's side strong chained into itself: its stun froze the opponent for the next one, up to 5 times | Side strong doesn't stun | opener: Stun | opener: None | `e216051` |
| Hard to escape up air juggles | Added DI: hold a direction to bend your launch | no DI | up to 15° | `9999cb3` |

## Changes from my own testing

Not from a playtest: found by testing the game directly.

| Finding | Before | After | Commit |
|---|---|---|---|
| DI at 22°: with good DI, side strong almost never killed (upward launches rarely reached the top blast zone) | 22° (first try) | 15° | `9999cb3` |
| Fighters could go under the stage, off screen | stage height 200 | 780 (walls run into the blast zone) | `9999cb3` |
| CPU VS CPU: a CPU on one side platform with its opponent on the other stood at the edge forever | 4 of 20 matches never ended | 71 of 72 ended (the last was level 1 vs level 1) | Dec 8 |
