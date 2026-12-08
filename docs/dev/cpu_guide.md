# CPU Opponent: How It Works

This guide explains `src/cpu.odin` as it is now. The first version of this
file was a step-by-step typing guide for the CP4 CPU (five states, one fixed
difficulty), which I typed myself. Since then the CPU has been rewritten
(levels 1 to 10, shielding, punishing, spacing, DI), so this guide now
explains the current code instead of walking through typing it.

To see the CP4 version I typed:

```
git show 0b57978:src/cpu.odin
```

How it changed since then (`git log --oneline -- src/cpu.odin`):

| Commit | What changed in the CPU |
|---|---|
| `0b57978` | First CPU (CP4): Approach, Attack, Retreat, Recover, Hitstun; reaction delay; waypoints |
| `ab73ced` | Stun and Slow openers: a stunned CPU, or one whose shield broke, waits like in hitstun |
| `2025c4e` | Shield added to the game; CPU lets go of buttons long enough for a slowed fighter |
| `e350936` | Jump squat: holds Jump for full hops; climbs onto a standing opponent's platform |
| `24803e2` | Better movement and recovery (air dash diagonally up toward the stage) |
| `cdf379d` | Levels 1 to 10; Space, Block and Punish states; jump-ins; late double jumps at low levels |
| `9999cb3` | DI, scaled by level |

---

## 1. The big idea

The CPU never moves its fighter directly. Every tick, `cpu_update` returns an
`Input` (the set of buttons held), exactly what `read_input` returns for a
keyboard. `match_update` in `game.odin` swaps one for the other:

```odin
input := read_input(g.bindings[i])
if i == 1 && g.mode == .Vs_Cpu {
	input = cpu_update(&g.cpu, f, g.fighters[0], g.stage, cpu_settings(g.cpu_config, g.cpu_level))
}
fighter_update(&f, input, g.stage)
```

So the CPU follows every rule a player follows: frame data, jump squat,
dash cooldown, hitstun, shield health, the half speed of a slowed fighter.
It can't do anything you couldn't do on a keyboard.

Two things make it feel less like a robot:

1. **Reaction delay.** It acts on what the opponent looked like a few ticks
   ago, not on what they are doing now.
2. **Decide once, not every tick.** When the opponent starts an attack, the
   CPU rolls once for "will I shield this?" and "will I punish this?".
   Rolling every tick would make even a 10% chance almost certain over a
   15-tick attack.

---

## 2. Types and levels

### `Cpu_State`

| State | F2 label | What it does |
|---|---|---|
| `Approach` | APPROACH | Walk, dash, jump toward the opponent (or a platform on the way up) |
| `Space` | SPACING | Wait just outside the opponent's reach, then go in |
| `Attack` | ATTACK | One attack, chosen for where the opponent is |
| `Block` | BLOCK | Shield an attack it saw coming |
| `Punish` | PUNISH | The opponent whiffed or got blocked: rush in and hit |
| `Retreat` | RETREAT | Back off for a moment after attacking |
| `Recover` | RECOVER | Off stage: get back on |
| `Hitstun` | HITSTUN | Being hit: no control, but it can still DI |

Hold **F2** in a match to see the current state above the CPU.

### `Cpu_Config` and `Cpu_Settings`

`data/cpu.json` has four fixed values and nine lists of 10 (one entry per
level, level 1 first):

| Field | Meaning | Level 1 → 10 |
|---|---|---|
| `reaction_ticks` | How late it sees you | 28 → 2 |
| `aggression` | Chance to keep attacking instead of retreating | 0.3 → 0.75 |
| `retreat_ticks` | How long a retreat lasts | 50 → 18 |
| `shield_chance` | Chance to shield an attack | 0 → 1 |
| `punish_chance` | Chance to punish a whiff | 0 → 1 |
| `spacing_chance` | Chance to wait outside your reach first | 0 → 0.8 |
| `hesitate_chance` | Chance to stand still before approaching | 0.6 → 0 |
| `recovery_skill` | 1 = double jumps early; lower = later (still makes it) | 0.2 → 1 |
| `di_chance` | Chance to DI a hit | 0 → 0.95 |

Fixed: `attack_range` 90, `dash_distance` 300, `space_margin` 25,
`default_level` 5.

`cpu_settings(config, level)` copies one level's values into a flat
`Cpu_Settings`, so the rest of the code just reads `settings.shield_chance`
and never deals with levels. `load_cpu_config` in `data.odin` refuses a list
that doesn't have exactly 10 values, with an error naming the list.

The level is chosen on character select (left/right on the CPU's card) and
shown in the HUD as "CPU LV5".

### `Cpu` (the CPU's memory)

| Field | Why it's there |
|---|---|
| `state`, `state_ticks`, `entered` | The state machine. `entered` is true on the first tick of a state, so the state can set itself up once |
| `released`, `min_release` | For `press` (section 3) |
| `target`, `target_is_opp` | Where Approach is heading |
| `jump_hold` | Ticks left to keep holding Jump (full hops) |
| `attack_dirs` | Directions held through the whole attack |
| `watching`, `will_shield`, `will_punish` | The one-time decision per opponent attack |
| `committed`, `jump_in`, `space_ticks`, `hesitate_left` | How it goes in (spacing, jump-in, hesitating) |
| `di_decided`, `di_input` | The one-time DI decision per hit |
| `seen`, `tick` | The reaction delay ring buffer |

---

## 3. `cpu_update`: the delay and button presses

```odin
size := len(cpu.seen)
cpu.seen[cpu.tick % size] = opponent
seen := opponent
delay := clamp(settings.reaction_ticks, 0, MAX_REACTION_TICKS)
if cpu.tick >= delay {
	seen = cpu.seen[(cpu.tick - delay) % size]
}
cpu.tick += 1
```

`seen` is a ring buffer of the last 61 copies of the opponent. Every tick it
writes the opponent into the next slot and reads the one from `delay` ticks
ago. Everything after this uses `seen`, never the real opponent, so the
delay applies to every decision: shielding, punishing, chasing. At level 1
(28 ticks, almost half a second) you can hit it before it "sees" you start.
At level 10 (2 ticks) it reacts almost instantly.

```odin
cpu.min_release = int(math.ceil(1 / me.time_scale))
input := cpu_think(cpu, me, seen, stage, settings)
if cpu.jump_hold > 0 {
	cpu.jump_hold -= 1
	input += {.Jump}
}
for &ticks, button in cpu.released {
	ticks = 0 if button in input else ticks + 1
}
```

**Why `press` and `released` exist.** Fighters react to a button being
*pressed* (up, then down), not to it being held. If the CPU put `.Jump` in
the input two ticks in a row, the second one would do nothing. `released`
counts how many ticks each button has been up, and `press` only adds a
button once it's been up for at least `min_release` ticks:

```odin
press :: proc(cpu: ^Cpu, input: ^Input, button: Button) {
	if cpu.released[button] >= cpu.min_release do input^ += {button}
}
```

`min_release` is 1 normally and 2 when slowed (a slowed fighter only reads
input every other tick, so it would miss a 1-tick release).

**Why `jump_hold`.** Letting go of Jump during jump squat makes a short hop.
So when the CPU jumps from the ground it sets `jump_hold` to the jump squat
length + 2, and `cpu_update` keeps Jump held until that runs out.

---

## 4. Helpers

| Helper | What it answers |
|---|---|
| `main_platform` | The solid stage (first platform that isn't soft) |
| `platform_under` | Which platform it's standing on, if any |
| `on_soft_platform` | Can it drop through? |
| `is_off_stage` | In the air past the stage's sides or below its top |
| `steer(dir)` | Left/Right, but never walks off the platform it's on (stops `EDGE_MARGIN`, 40 px, from the edge) |
| `room_ahead(dir)` | Distance to the stage edge that way (so it doesn't dash off) |
| `jump_reach` | How much higher it can still get (jump + double jump, ×0.9 margin), from `v² / 2g` |
| `waypoint` | Where to head: the opponent, or if they're too high to reach, the platform that gets it closest to them |
| `choose_attack(dx, dy)` | Which attack fits (table below) |
| `ground_reach` | How far the opponent's ground attacks reach (for spacing) |
| `attack_threatens(margin)` | Would the opponent's attack hit it where it stands? |
| `opponent_open(delay)` | Is the opponent stuck in recovery or landing lag, and for how long? |
| `can_shield` | Grounded, shield not broken, and in Idle/Walk/Run/Shield |

`choose_attack`:

| Situation | Attack |
|---|---|
| Ground, closer than 55 px | Jab |
| Ground, farther | Side strong or neutral special (50/50) |
| Air, opponent 40+ px above | Up air |
| Air, opponent 40+ px below | Down air |
| Air, facing them | Forward air |
| Air, they're behind | Neutral special, B-reversed toward them |

On the ground it also holds the direction toward the opponent, so it turns
to face them before the attack comes out.

`attack_threatens` only counts startup and active frames. An earlier version
counted recovery frames too, and the CPU flipped between Block and Punish
in the same tick (still "threatened", so block; already "open", so punish).
It also widens the hitbox by `THREAT_MARGIN` (12 px) because the CPU sees you
slightly late.

`opponent_open` divides the ticks left by the opponent's `time_scale` (a
slowed opponent takes longer to finish) and subtracts the reaction delay,
since that time has already passed by the time the CPU sees it.

---

## 5. `cpu_think`: the state machine

`cpu_think` runs in four steps every tick.

### Step 1: being hit overrides everything

```odin
if me.state == .Hitstun || me.state == .Stunned || me.state == .Shield_Broken {
	cpu_set_state(cpu, .Hitstun)
	cpu.watching = false
	frozen := me.state == .Stunned || (me.state == .Hitstun && me.hitstop_left > 0)
	if !frozen {
		cpu.di_decided = false
		return {}
	}
	if !cpu.di_decided {
		cpu.di_decided = true
		cpu.di_input = {}
		if rand.float32() < settings.di_chance do cpu.di_input = cpu_di(me, opponent, stage)
	}
	return cpu.di_input
}
```

While frozen (hitstop, or stunned), the direction it holds is read as DI
when the launch happens. It decides once per hit, using `di_chance`, then
holds that direction until the launch. Once it's flying it holds nothing.

Then, if it's off stage and not already recovering, it switches to Recover.

### Step 2: watch the opponent's attacks

```odin
if opponent.state == .Attack && !cpu.watching {
	cpu.watching = true
	cpu.will_shield = rand.float32() < settings.shield_chance
	cpu.will_punish = rand.float32() < settings.punish_chance
} else if opponent.state != .Attack && opponent.state != .Landing {
	cpu.watching = false
}
```

The first tick it sees an attack, it rolls both chances once. It keeps
watching through the attack and any landing lag, then resets.

### Step 3: interrupts (Block, Punish)

- From Approach, Space, Retreat or Punish: if it decided to shield, can
  shield, and the attack threatens it → **Block**.
- From Approach, Space or Retreat: if the opponent is open, it decided to
  punish, the opponent is within 100 px vertically, and it can run there
  before they recover (`ticks_left × run_speed > distance − attack_range`)
  → **Punish**.

Attack, Recover and Hitstun are never interrupted, so the CPU can't block
in the middle of its own attack (a player can't either).

### Step 4: the current state

**Hitstun:** reaching this case means hitstun just ended → Approach.

**Approach:**
1. On entry (`entered`): maybe hesitate for 15–44 ticks (`hesitate_chance`),
   and maybe go to Space for 20–69 ticks (`spacing_chance`). If it doesn't
   space, it's `committed`: it won't space again until it attacks.
2. If `jump_in` is set, it's on the ground, level with the opponent, and
   within `JUMP_IN_DISTANCE` (220 px): full hop toward them. The aerial comes
   out later, once it's in range in the air.
3. In range (90 px across, from 140 above to 60 below) → `cpu_attack`. Two
   exceptions: if the opponent is standing on a platform above, it climbs up
   instead of up-airing through the platform; if it's below them in the air
   with a double jump left, it uses that to land on their platform first.
4. Otherwise → `cpu_move_toward`.

**Space:** Keeps the gap at `ground_reach + space_margin` (just outside your
longest ground attack): backs off if more than 10 px closer than that, walks
in if more than 30 px farther, and turns to face you in between. It ends
when its time runs out or either fighter leaves the ground; then it goes in
on foot, or 25% of the time (`JUMP_IN_CHANCE`) with a jump-in. Against a
player who throws out side strong whenever it walks in, this is what makes
it wait for the whiff instead.

**Attack:** Holds `attack_dirs` (so B-reverse and slowed fighters work),
waits for the attack to start and then finish, then rolls `aggression`:
Approach again, or Retreat.

**Block:** Holds Shield while the attack still threatens it (and the shield
has more than 8 health), or while in shieldstun. When it's over: Punish if
it decided to and the opponent is close enough, otherwise Approach.

**Punish:** Rushes in (dashing if more than 120 px away with room) and
attacks as soon as it's in range. Gives up once the opponent can act again.
It waits one tick if it's still shielding, since an attack can't come out
of shield.

**Retreat:** Walks away (never off the edge) for `retreat_ticks`, then
Approach.

**Recover:** Back on the ground → Approach. Otherwise `cpu_recover`.

---

## 6. `cpu_move_toward`

```odin
if me.grounded || cpu.target_is_opp || cpu.state_ticks == 0 {
	cpu.target, cpu.target_is_opp = waypoint(me, opponent, stage)
}
```

It picks a new target on the ground. In the air it keeps the platform it
was jumping for (a player commits to a jump the same way), unless the
target is the opponent, who is followed every tick.

- **On the ground:** target above and within 150 px across → full hop.
  Opponent below and it's on a soft platform → hold Down to drop through.
  Stopped at a soft platform's edge with the target past it (the other side
  platform) → hop across (`cpu_jump`, the same full hop).
  Far away (over `dash_distance`, 300 px) with room → dash.
- **In the air:** double jump once it starts falling, if still below the
  target.

---

## 7. `cpu_recover`

It heads for the nearest point 40 px inside the stage's edge. If it's below
the stage's top and between its sides, it heads out past the nearest edge
first (the walls run down to the blast zone, so it can't come up through
the middle).

Then, in order:

1. Falling below its `jump_line` with a double jump left → double jump.
2. Still above the stage's top, more than 40 px away → air dash sideways
   toward it.
3. Below the top, double jump used → air dash diagonally up (Up + Dash).

`jump_line` is where recovery skill shows up:

```odin
skill := clamp(settings.recovery_skill, 0, 1)
if gap > RECOVERY_LATE_GAP do skill = 1
jump_line := main.y - 40 + (1 - skill) * (RECOVERY_LATE_MAX + 40)
```

At skill 1 it double jumps 40 px above the stage's top. At skill 0 it waits
until 60 px below it (`RECOVERY_LATE_MAX`), like a nervous player. But it
only waits like that within 120 px (`RECOVERY_LATE_GAP`) of where it's
heading: farther out, waiting would kill it, so it plays it safe. Tested at
every level up to 160 px out: 0 falls.

---

## 8. `cpu_di`

```odin
if me.damage < CPU_SURVIVAL_DI_DAMAGE {
	return {.Right} if me.pos.x >= opponent.pos.x else {.Left}
}
```

Below 60% damage a combo is the danger, so it DIs away from the opponent
(this is what gets it out of up air juggles).

At 60% and up a KO is the danger. It tries all 8 directions with
`di_launch` (the same function the game uses for a player's DI) and keeps
the one that bends the launch most toward a point 150 px above the stage's
centre. If none is better than not DIing, it holds nothing.

For a stunned CPU, the launch direction is the stun's built-up direction
(`stun_dir_total`) instead of its velocity, since it isn't moving yet.

Kill % from side strong with DI at 15° (no DI / CPU DI):

| Attack | Centre | Edge |
|---|---|---|
| Lucy side strong | 160 / 200 | 105 / 120 |
| David side strong | 160 / 285 | 90 / 210 |

---

## 9. Testing checklist

Play vs CPU and hold **F2** to see its state.

| Test | Level | Expect |
|---|---|---|
| Stand still | 1 | Sometimes pauses before walking in; never shields |
| Stand still | 10 | SPACING just outside your reach, then goes in on foot or with a jump-in |
| Side strong as it walks in | 1 / 4 | Walks into it, gets KO'd |
| Side strong as it walks in | 7 / 10 | BLOCK, then PUNISH after the whiff |
| Whiff an attack near it | 10 | PUNISH every time |
| Knock it off stage (up to 160 px out) | 1 and 10 | RECOVER, makes it back; level 1 double jumps late |
| Stand on a high platform | any | Jumps to the platform below, then onto yours |
| Stand on one side platform, CPU on the other | any | Hops across to you (used to stand at its edge forever) |
| CPU VS CPU, any characters, levels 3 to 10 | both | The match ends in 1.5 to 5 minutes, no self-destructs |
| Up air juggle at low % | 10 | DIs out after a hit or two |
| Side strong at 150% | 1 / 10 | Level 1 dies; level 10 often lives (DIs toward the stage) |
| Slow it with an opener | any | Still jumps, dashes and attacks (buttons released long enough) |

Bot test results (a bot that only side-strongs when the CPU walks in,
10 × 60 s per level):

| Level | Times caught | Blocked | CPU KOs | P1 KOs |
|---|---|---|---|---|
| 1 | 325 | 0 | 10 | 0 |
| 4 | 298 | 0 | 10 | 0 |
| 5 | 131 | 73 | 3 | 2 |
| 7 | 85 | 105 | 0 | 9 |
| 10 | 18 | 210 | 0 | 11 |

---

## 10. Demo talking points

- **Same inputs as a player.** It returns button presses; it can't do
  anything you can't.
- **Reaction delay** is a ring buffer of the opponent's past states. The
  level is mostly how far back it looks (28 ticks at level 1, 2 at level 10).
- **Decide once per event** (per attack, per hit) instead of rolling every
  tick, so the chances in `cpu.json` mean what they say.
- **All tuning is data.** Each level is a column in `data/cpu.json`; no code
  changes to rebalance.
- **Pathfinding is one rule** (`waypoint`): if you can't reach them, go to
  the platform that gets you closest. Enough for this stage.
- **Known limits:** no combos (it picks one attack at a time), no ledge or
  wall play. Combo routes per character are on the after-game list in
  `docs/dev/scope.md`.

---

## Attribution

- CP4 version (`0b57978`): typed by me from an AI-provided, line-by-line
  explained example (the first version of this guide).
- Everything since (levels, Space/Block/Punish, recovery, DI): written by
  Claude Code from my choices. See `ATTRIBUTION.md`.
- This guide: Claude Code (Anthropic).
