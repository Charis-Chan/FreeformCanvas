# CPU Opponent (CP4)

The CPU plays player 2 when **VS CPU** is chosen on the title screen, and both
players in **CPU VS CPU** (each side has its own CPU and level). The code
is in `src/cpu.odin`, and its tuning is in `data/cpu.json` (F5 reloads it).

**Level:** on character select, once player 1 has locked in their own
character, W / S set the CPU's level from 1 to 10 (and A / D its character). It's shown next to the CPU's name in
the match. See [Levels](#levels) below.

## How it plugs into the game

The CPU never moves its fighter directly. Each tick it decides which buttons
to hold and returns an `Input`, the same type the keyboard fills in for a
player. So the CPU:

- uses the same movement (walk, jump, double jump, dash, air dash, dropping
  through platforms) and the same frame data as a player
- hits and gets hit through the same collision, damage, knockback and hitstun
- can be slowed by David's Slow like anyone else, because the time scale is
  applied to the fighter and not to the CPU

The only difference from a player is where the buttons come from.

**Reaction time:** the CPU sees the opponent as they were `reaction_ticks`
ago (from 28 ticks, about 0.47 s, at level 1 to 2 ticks at level 10), the way a person reacts to what they saw a
moment ago. It controls its own fighter instantly, like a player does. So it
reacts to your moves late, which makes it fair and beatable, but it never
misjudges its own jumps, edges or recovery. An earlier version delayed its
button presses instead, and that caused it to overshoot edges, waste its
double jump and recover too late.

## State machine

| State | What it does |
|---|---|
| **Approach** | Moves toward the opponent (or toward a platform on the way up to them). Jumps or drops through platforms to change height, and dashes to close a long gap. Never walks off the edge of a platform. If you're standing on a platform above it, it climbs up rather than attacking from below. On entering, it may stand still for a moment (`hesitate_chance`) or go to Space first (`spacing_chance`). After spacing, it sometimes goes in with a jump and an aerial instead of on foot. |
| **Space** | Waits just outside your ground attacks' reach (`space_margin` past it), stepping in or out to keep that distance, for a random 20 to 70 ticks; then goes back to Approach and commits to going in. |
| **Attack** | Uses one attack, picked for where the opponent is: jab (very close), side strong or neutral special (ground), up air (opponent above), down air (below), forward air (in front), or a B-reversed neutral special (behind). |
| **Block** | Holds shield while an attack it saw coming would hit it, until that attack reaches its ending (or the shield is nearly broken). |
| **Punish** | You missed an attack (or it blocked one, or you're in landing lag after an aerial): it rushes in (dashing if far) and attacks before you can act. Gives up once you can act again. |
| **Retreat** | Backs away for `retreat_ticks`, so it doesn't attack nonstop. |
| **Recover** | Off the stage: double jumps and air dashes back to the nearest edge. |
| **Hitstun** | Being hit: no control, but during the hitstop (or a stun) it holds a direction to DI, if it decided to DI this hit (`di_chance`). |

**Reading your attacks:** when the CPU sees you start an attack, it decides
once, for that attack, whether it will shield it (`shield_chance`) and
whether it will punish it (`punish_chance`). It doesn't get a new roll every
tick, so a level with a 50% shield chance blocks about half your attacks, not
nearly all of them. It only shields an attack whose hitbox would actually
reach it (with a 12 px margin, `THREAT_MARGIN` in the code), so if it's
spacing properly your attack whiffs instead and it can punish. Because it
sees you late, an attack whose startup is shorter than its reaction time
can't be shielded: at level 1 it can't react to anything; side strong (15
frames of startup) can be blocked from level 5 up.

Transitions:

| From | To | When |
|---|---|---|
| any state | **Hitstun** | it gets hit |
| any state except Recover | **Recover** | it's off the stage (past either side, or below the top) |
| Hitstun | **Recover** | hitstun ends while off the stage |
| Hitstun | **Approach** | hitstun ends on the stage |
| Approach | **Space** | on entering Approach, a roll under `spacing_chance` (not right after spacing) |
| Space | **Approach** | its waiting time is up, or either fighter leaves the ground or they're at different heights |
| Approach, Space, Retreat, Punish | **Block** | you start an attack that would reach it, it decided to shield this one, and it's standing somewhere it can shield |
| Block | **Punish** | your attack is over or in its ending, it decided to punish this one, and you're close |
| Block | **Approach** | your attack is over and it isn't punishing |
| Approach, Space, Retreat | **Punish** | you're in an attack's ending (or landing lag), it decided to punish, and it can reach you before you can act |
| Punish | **Attack** | it's in attack range |
| Punish | **Approach** | you can act again |
| Approach | **Attack** | the opponent is in attack range |
| Attack | **Approach** | the attack ends, and a random roll is under `aggression` |
| Attack | **Retreat** | the attack ends, and the roll is over `aggression` |
| Retreat | **Approach** | `retreat_ticks` have passed |
| Recover | **Approach** | it lands on a platform |

```mermaid
stateDiagram-v2
    [*] --> Approach
    Approach --> Space: spacing roll
    Space --> Approach: wait over
    Approach --> Block: your attack would hit it
    Space --> Block: your attack would hit it
    Retreat --> Block: your attack would hit it
    Block --> Punish: attack over, punish roll
    Block --> Approach: attack over
    Approach --> Punish: you missed
    Space --> Punish: you missed
    Retreat --> Punish: you missed
    Punish --> Attack: in range
    Punish --> Approach: you can act again
    Approach --> Attack: opponent in range
    Attack --> Approach: attack ends (aggression roll)
    Attack --> Retreat: attack ends (aggression roll)
    Retreat --> Approach: retreat time over
    Approach --> Recover: off the stage
    Attack --> Recover: off the stage
    Retreat --> Recover: off the stage
    Recover --> Approach: landed
    Approach --> Hitstun: got hit
    Attack --> Hitstun: got hit
    Retreat --> Hitstun: got hit
    Recover --> Hitstun: got hit
    Space --> Hitstun: got hit
    Block --> Hitstun: got hit
    Punish --> Hitstun: got hit
    Hitstun --> Approach: hitstun ends, on stage
    Hitstun --> Recover: hitstun ends, off stage
```

With F2 on, the CPU's current state is shown above its head.

## Movement: steering, with waypoints for height

**Choice:** steering toward a target point. The target is usually the
opponent. If they're higher up than a jump and double jump can reach, the
target is the platform that gets the CPU closest to them on the way up
(`waypoint`). The target is picked on the ground and kept through the jump,
the way a player commits to a jump. Recovery is the same idea, with the
nearest safe point on the stage's edge as the target.

**Why steering:**

- The stage is a single screen with one main platform and three small
  platforms. There are no walls or corridors to route around. The only
  "obstacle" is height, and one rule handles that: if the opponent is out of
  jump range, go to the platform in between first.
- The opponent moves every tick, so the target changes every tick. Steering
  recalculates from scratch each tick for almost nothing. A planned path
  would be out of date as soon as it was made.
- In a platform fighter, how the CPU moves is part of how it fights (spacing,
  backing off, recovering). Steering gives that directly.

**Side platform to side platform:** the CPU never walks off a platform's edge
(`steer` stops it 40 px short). With the opponent on the other side platform,
at the same height, there was no reason to jump or drop, so it stood at the
edge for good. Two CPUs in CPU VS CPU did this to each other until the match
never ended (4 of 20 test matches). Now, stopped at a soft platform's edge
with its target further on, it hops across. The main stage is under every soft
platform, so a hop that falls short is safe.

**Why not A\* or another graph search:** with four platforms, a search would
always produce the same answer the waypoint rule does, at much more cost and
complexity. It would only be worth it on a stage with many platforms, walls,
or routes where going away from the opponent is the way to reach them. This
stage has none of those.

**Why not scripted movement:** a fixed pattern ignores the player. The CPU
has to respond to where you are and what you do, or it's only a moving
obstacle.

## Levels

Each level is a set of values in `data/cpu.json`: every per-level list has
10 values, level 1 first. A missing or short list is an error on load (and on
F5), instead of quietly leaving the higher levels at 0.

| Value (per level) | Level 1 | Level 5 | Level 10 | Effect |
|---|---|---|---|---|
| `reaction_ticks` | 28 | 13 | 2 | How late it sees what you do. Lower is harder. |
| `shield_chance` | 0 | 0.35 | 1 | Chance to shield an attack it sees coming in time. |
| `punish_chance` | 0 | 0.3 | 1 | Chance to punish a missed or blocked attack. |
| `spacing_chance` | 0 | 0.3 | 0.8 | Chance to wait outside your reach before going in, instead of walking straight in. |
| `hesitate_chance` | 0.6 | 0.2 | 0 | Chance to stand still for a moment before approaching. |
| `aggression` | 0.3 | 0.5 | 0.75 | Chance to keep attacking after an attack instead of backing off. |
| `retreat_ticks` | 50 | 30 | 18 | How long it backs off for. |
| `di_chance` | 0 | 0.4 | 0.95 | Chance to DI a hit: away from you at low damage (to escape combos like up air juggles), toward the middle of the stage at 60% and up (to survive). |
| `recovery_skill` | 0.2 | 0.6 | 1 | 1 = double jumps as soon as it's near the stage's top; lower waits until up to 60 px below it, but only when it's within 120 px of the edge, so it never waits itself to death. |

Level 10 is meant to be near-perfect: it shields every attack it can see in
time and punishes every miss. It can still be beaten by attacks faster than
its 2-tick reaction, by crossing it up, or by baiting its shield and hitting
it from the air.

**Tested** (simulated, the side strong player is a script that swings
whenever the CPU walks within 150 px, 10 minutes per level):

| Level | Times it got caught | Side strongs it blocked | Its hits on you | Its stocks lost | Your stocks lost |
|---|---|---|---|---|---|
| 1 | 325 | 0 | 44 | 10 | 0 |
| 4 | 298 | 0 | 87 | 10 | 0 |
| 5 | 131 | 73 | 271 | 3 | 2 |
| 7 | 85 | 105 | 383 | 0 | 9 |
| 10 | 18 | 210 | 477 | 0 | 11 |

(Side strong doesn't stun any more, so every side strong that lands is its
own "catch"; that's why level 1 is caught more often than before. DI and
getting the double jump back on hit are why it loses far fewer stocks from
level 5 up.)

Recovery: knocked off 48 different ways (both sides, four heights, three
speeds, normal and slowed), no level fell from up to 160 px past the edge.
From 260 px past and below the stage's top, every level falls the same way:
that's a real KO, not the CPU giving up. Every level still climbs to an
opponent standing on the top platform, normal speed and slowed.

## Tuning (`data/cpu.json`)

The per-level values are in [Levels](#levels) above. The rest are the same
at every level:

| Value | Effect |
|---|---|
| `default_level` | The level selected when the game starts. |
| `attack_range` | How close it has to be before it attacks. |
| `dash_distance` | It dashes toward you when farther away than this. |
| `space_margin` | When spacing, how far outside your reach it waits. |

## Known limits

- It reacts to where you were 0.2 s ago, so a fast cross-up can make it
  attack the wrong way. That's intended: it's how a human gets fooled too.
- It only shields on the ground, and never in the air.
- It doesn't use openers on purpose, or cancels; it picks one attack at a
  time.
- Levels 1 to 4 react too slowly to block side strong at all. That's
  intended: on those levels it loses to a well-timed side strong.
- A fighter that's stunned can't shield or move, so the CPU can't escape a
  stun combo once it starts (nor can a player). Lucy's side strong doesn't
  stun, so it no longer chains into itself.
