package main

import "core:math"
import "core:math/linalg"
import "core:math/rand"
import rl "vendor:raylib"

// The CPU opponent. It doesn't move the fighter itself: each tick it decides
// which buttons to hold and hands back an Input, exactly like a keyboard
// would. So it obeys the same rules as a player (frame data, jumps, dashes,
// hitstun, shield) and gets hit by the same collision.

Cpu_State :: enum {
	Approach, // move toward the opponent
	Space,    // wait just outside the opponent's reach, then go in
	Attack,   // one attack, chosen for where the opponent is
	Block,    // shield an attack it saw coming
	Punish,   // the opponent missed (or got blocked): rush in and hit them
	Retreat,  // back off for a moment
	Recover,  // off the stage: get back to it
	Hitstun,  // being hit: no control, wait it out
}

CPU_LEVELS :: 10

// Tuning, loaded from data/cpu.json. The [CPU_LEVELS] values have one entry
// per level (level 1 first).
Cpu_Config :: struct {
	default_level:  int, // level picked on the title screen when the game starts
	attack_range:   f32, // horizontal distance at which it starts an attack
	dash_distance:  f32, // dash toward the opponent when farther than this
	space_margin:   f32, // how far outside the opponent's reach it waits when spacing

	reaction_ticks:  [CPU_LEVELS]int, // how late it sees what you do (0 = instant)
	aggression:      [CPU_LEVELS]f32, // 0..1: chance to keep attacking instead of retreating
	retreat_ticks:   [CPU_LEVELS]int, // how long a retreat lasts
	shield_chance:   [CPU_LEVELS]f32, // 0..1: chance to shield an attack it sees coming
	punish_chance:   [CPU_LEVELS]f32, // 0..1: chance to punish a missed or blocked attack
	spacing_chance:  [CPU_LEVELS]f32, // 0..1: chance to wait outside your reach instead of walking straight in
	hesitate_chance: [CPU_LEVELS]f32, // 0..1: chance to stand still for a moment before approaching
	recovery_skill:  [CPU_LEVELS]f32, // 0..1: 1 = double jumps as early as it can; lower = later (still makes it)
	di_chance:       [CPU_LEVELS]f32, // 0..1: chance to DI a hit (see cpu_di)
}

// The values for one level, picked out of Cpu_Config.
Cpu_Settings :: struct {
	reaction_ticks:  int,
	aggression:      f32,
	retreat_ticks:   int,
	shield_chance:   f32,
	punish_chance:   f32,
	spacing_chance:  f32,
	hesitate_chance: f32,
	recovery_skill:  f32,
	di_chance:       f32,
	attack_range:    f32,
	dash_distance:   f32,
	space_margin:    f32,
}

cpu_settings :: proc(config: Cpu_Config, level: int) -> Cpu_Settings {
	i := clamp(level, 1, CPU_LEVELS) - 1
	return {
		reaction_ticks  = config.reaction_ticks[i],
		aggression      = config.aggression[i],
		retreat_ticks   = config.retreat_ticks[i],
		shield_chance   = config.shield_chance[i],
		punish_chance   = config.punish_chance[i],
		spacing_chance  = config.spacing_chance[i],
		hesitate_chance = config.hesitate_chance[i],
		recovery_skill  = config.recovery_skill[i],
		di_chance       = config.di_chance[i],
		attack_range    = config.attack_range,
		dash_distance   = config.dash_distance,
		space_margin    = config.space_margin,
	}
}

MAX_REACTION_TICKS :: 60

Cpu :: struct {
	state:       Cpu_State,
	state_ticks: int, // ticks spent in the current state
	entered:     bool, // just switched state (cleared by the state that uses it)
	// For each button, how many ticks in a row it hasn't been held (see press).
	released:    [Button]int,
	min_release: int, // ticks a button must be let go before pressing it again
	// Where Approach is heading. Chosen on the ground and kept through a
	// jump (a player commits to a jump the same way), except when it's the
	// opponent, who is followed every tick.
	target:        Vec2,
	target_is_opp: bool,

	// Ticks left to keep holding Jump, so a jump from the ground is a full
	// hop (letting go during the jump squat would make it a short hop).
	jump_hold: int,

	// The directions of the current attack (e.g. Up for up air, Right to
	// face right). Held for the whole attack, so a slowed fighter that skips
	// a tick still sees them, and B-reverse has time to happen.
	attack_dirs: Input,

	// Reading the opponent's attacks. When it sees a new one start, it
	// decides once whether it will shield it and whether it will punish it,
	// so it doesn't get a fresh roll every tick.
	watching:     bool, // currently watching an opponent attack
	will_shield:  bool,
	will_punish:  bool,
	// Spacing: Approach decides once on entry whether to go straight in.
	committed:     bool, // going in this time (no more spacing until it attacks)
	jump_in:       bool, // going in with a jump and an aerial instead of on foot
	space_ticks:   int,  // how long to wait in Space before going in
	hesitate_left: int,  // ticks left standing still before approaching

	// DI: decided once per hit, held until the launch.
	di_decided: bool,
	di_input:   Input,

	// The reaction delay: what the opponent looked like on each recent
	// tick. The CPU acts on the one from reaction_ticks ago.
	seen: [MAX_REACTION_TICKS + 1]Fighter,
	tick: int,
}

cpu_set_state :: proc(cpu: ^Cpu, state: Cpu_State) {
	if cpu.state != state {
		cpu.state = state
		cpu.state_ticks = 0
		cpu.entered = true
	}
}

EDGE_MARGIN :: 40 // how far inside the stage's edge counts as safe
JUMP_IN_CHANCE :: 0.25    // after spacing, how often it goes in with a jump instead of on foot
JUMP_IN_DISTANCE :: 220  // how far away it starts that jump
THREAT_MARGIN :: 12 // how much bigger than the real hitbox it treats an attack when deciding to shield

// The solid platform everyone fights on (the first one that isn't soft).
main_platform :: proc(stage: Stage) -> rl.Rectangle {
	for p in stage.platforms {
		if !p.soft do return p.rect
	}
	return {}
}

// The platform the fighter is standing on, if any (even with the body
// hanging over its edge).
platform_under :: proc(me: Fighter, stage: Stage) -> (rect: rl.Rectangle, standing: bool) {
	if !me.grounded do return
	half_w := me.character.stats.size.x / 2
	for p in stage.platforms {
		r := p.rect
		if me.pos.y == r.y && me.pos.x + half_w > r.x && me.pos.x - half_w < r.x + r.width {
			return r, true
		}
	}
	return
}

on_soft_platform :: proc(me: Fighter, stage: Stage) -> bool {
	for p in stage.platforms {
		if p.soft && me.grounded && me.pos.y == p.rect.y do return true
	}
	return false
}

// Past the sides of the main stage, or below its top. Standing on anything
// counts as on stage, even with the body hanging over an edge.
is_off_stage :: proc(me: Fighter, stage: Stage) -> bool {
	if me.grounded do return false
	main := main_platform(stage)
	return me.pos.x < main.x || me.pos.x > main.x + main.width || me.pos.y > main.y + 1
}

// Moves in `dir` (+1 right, -1 left), but never walks off the platform it's
// standing on (it leaves a soft platform by dropping through instead).
steer :: proc(me: Fighter, stage: Stage, dir: f32) -> Input {
	if under, standing := platform_under(me, stage); standing {
		if dir > 0 && me.pos.x > under.x + under.width - EDGE_MARGIN do return {}
		if dir < 0 && me.pos.x < under.x + EDGE_MARGIN do return {}
	}
	return {.Right} if dir > 0 else {.Left}
}

// How far the fighter can go in `dir` before the main stage's edge.
room_ahead :: proc(me: Fighter, stage: Stage, dir: f32) -> f32 {
	main := main_platform(stage)
	if dir > 0 do return main.x + main.width - me.pos.x
	return me.pos.x - main.x
}

// Adds `button` only if it has been let go for long enough, so the fighter
// sees a fresh press (fighters react to presses, not to buttons being held).
// A slowed fighter only reads input every other tick, so it needs a longer
// release, or it never sees the button come up at all.
press :: proc(cpu: ^Cpu, input: ^Input, button: Button) {
	if cpu.released[button] >= cpu.min_release do input^ += {button}
}

// How much higher the fighter can still get from here, with a margin: a
// jump if it's on the ground (or what's left of its rise if it's already
// going up), plus a double jump if it has one left.
// Height of a jump = speed^2 / (2 x gravity).
jump_reach :: proc(me: Fighter) -> f32 {
	s := me.character.stats
	reach: f32
	if me.grounded {
		reach = s.jump_velocity * s.jump_velocity / (2 * s.gravity)
	} else if me.vel.y < 0 {
		reach = me.vel.y * me.vel.y / (2 * s.gravity)
	}
	if me.air_jumps_left > 0 {
		reach += s.double_jump_velocity * s.double_jump_velocity / (2 * s.gravity)
	}
	return reach * 0.9
}

// Where to head for. Usually the opponent; but if they're higher than a jump
// and double jump can reach, the platform that gets it closest to them on
// the way up. The stage is a handful of platforms, so this one rule is all
// the pathfinding it needs.
waypoint :: proc(me, opponent: Fighter, stage: Stage) -> (target: Vec2, is_opponent: bool) {
	reach := jump_reach(me)
	if me.pos.y - opponent.pos.y <= reach do return opponent.pos, true

	best := opponent.pos
	best_dist: f32 = max(f32)
	for p in stage.platforms {
		top := p.rect.y
		rise := me.pos.y - top
		// Must be above us, reachable, and below the opponent.
		if rise < 20 || rise > reach || top <= opponent.pos.y do continue
		// The point on this platform closest to the opponent.
		x := clamp(opponent.pos.x, p.rect.x + EDGE_MARGIN, p.rect.x + p.rect.width - EDGE_MARGIN)
		if dist := abs(x - opponent.pos.x); dist < best_dist {
			best_dist = dist
			best = {x, top}
		}
	}
	return best, best == opponent.pos
}

// Picks the attack that fits where the opponent is. On the ground the held
// direction turns the fighter to face them first.
choose_attack :: proc(me: Fighter, dx, dy: f32) -> Input {
	toward: Input = {.Right} if dx > 0 else {.Left}
	if me.grounded {
		if abs(dx) < 55 do return toward + {.Attack}         // jab
		if rand.float32() < 0.5 do return toward + {.Strong} // side strong
		return toward + {.Special}                           // neutral special
	}
	if dy < -40 do return {.Up, .Attack}   // up aerial
	if dy > 40 do return {.Down, .Attack}  // down aerial
	facing_them := (dx > 0) == (me.facing > 0)
	if facing_them do return {.Attack}     // forward aerial
	return toward + {.Special}             // behind us: neutral special, B-reversed toward them
}

// How far in front of its centre a fighter's ground attacks reach, plus the
// other fighter's half width: stand farther away than this and none of
// them can hit you.
ground_reach :: proc(attacker, victim: Fighter) -> f32 {
	reach: f32
	for move in ([]Move{.Jab, .Side_Strong, .Neutral_Special}) {
		box := attacker.character.moves[move].hitbox
		reach = max(reach, box.x + box.width)
	}
	return reach + victim.character.stats.size.x / 2
}

// Would the opponent's current attack still hit `me` where it stands (it
// hasn't reached its ending yet)? `margin` widens the check a little, since
// the CPU sees the opponent a moment late.
attack_threatens :: proc(opponent, me: Fighter, margin: f32) -> bool {
	if opponent.state != .Attack do return false
	a := opponent.character.moves[opponent.move]
	if opponent.state_frame >= a.startup + a.active do return false
	box := a.hitbox
	box.x = opponent.pos.x + box.x if opponent.facing > 0 else opponent.pos.x - box.x - box.width
	box.y = opponent.pos.y + box.y
	box.x -= margin
	box.y -= margin
	box.width += 2 * margin
	box.height += 2 * margin
	return rl.CheckCollisionRecs(box, fighter_body(me))
}

// Is the opponent stuck in an attack's ending (or in landing lag), and
// roughly how many ticks it has left? `delay` is how late the CPU saw it,
// which is already gone from what's left.
opponent_open :: proc(opponent: Fighter, delay: int) -> (ticks_left: int, open: bool) {
	#partial switch opponent.state {
	case .Attack:
		a := opponent.character.moves[opponent.move]
		if opponent.state_frame < a.startup + a.active do return 0, false // still dangerous
		ticks_left = attack_total_frames(a) - opponent.state_frame
	case .Landing:
		ticks_left = opponent.landing_lag_left
	case:
		return 0, false
	}
	// A slowed opponent takes longer to finish.
	ticks_left = int(f32(ticks_left) / opponent.time_scale) - delay
	return ticks_left, ticks_left > 0
}

// Can the fighter put its shield up from what it's doing now?
can_shield :: proc(me: Fighter) -> bool {
	return me.grounded && me.shield_health > 0 &&
		(me.state == .Idle || me.state == .Walk || me.state == .Run || me.state == .Shield)
}

// Called once per game tick. Returns the buttons the CPU's fighter holds.
cpu_update :: proc(cpu: ^Cpu, me, opponent: Fighter, stage: Stage, settings: Cpu_Settings) -> Input {
	// Remember the opponent as it is now, and look at it as it was
	// reaction_ticks ago (or as it is now, early in the match).
	size := len(cpu.seen)
	cpu.seen[cpu.tick % size] = opponent
	seen := opponent
	delay := clamp(settings.reaction_ticks, 0, MAX_REACTION_TICKS)
	if cpu.tick >= delay {
		seen = cpu.seen[(cpu.tick - delay) % size]
	}
	cpu.tick += 1

	cpu.min_release = int(math.ceil(1 / me.time_scale))
	input := cpu_think(cpu, me, seen, stage, settings)
	if cpu.jump_hold > 0 {
		cpu.jump_hold -= 1
		input += {.Jump}
	}
	for &ticks, button in cpu.released {
		ticks = 0 if button in input else ticks + 1
	}
	cpu.state_ticks += 1
	return input
}

// Starts an attack toward the opponent.
cpu_attack :: proc(cpu: ^Cpu, me: Fighter, dx, dy: f32) -> Input {
	attack := choose_attack(me, dx, dy)
	cpu.attack_dirs = attack & DIRECTIONS
	cpu.committed = false
	cpu.jump_in = false
	cpu_set_state(cpu, .Attack)
	return attack
}

// The state machine: what to do in each state, and when to switch.
cpu_think :: proc(cpu: ^Cpu, me, opponent: Fighter, stage: Stage, settings: Cpu_Settings) -> Input {
	// Getting hit (or stunned, or a broken shield) overrides everything.
	if me.state == .Hitstun || me.state == .Stunned || me.state == .Shield_Broken {
		cpu_set_state(cpu, .Hitstun)
		cpu.watching = false
		// No control, but the direction it holds still DIs the launch.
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
	cpu.di_decided = false
	if cpu.state != .Recover && is_off_stage(me, stage) {
		cpu_set_state(cpu, .Recover)
	}

	input: Input
	dx := opponent.pos.x - me.pos.x // + = opponent is to the right
	dy := opponent.pos.y - me.pos.y // + = opponent is below

	// Watching the opponent's attacks: decide once per attack whether to
	// shield it and whether to punish it afterwards.
	if opponent.state == .Attack && !cpu.watching {
		cpu.watching = true
		cpu.will_shield = rand.float32() < settings.shield_chance
		cpu.will_punish = rand.float32() < settings.punish_chance
	} else if opponent.state != .Attack && opponent.state != .Landing {
		cpu.watching = false
	}

	// An attack coming its way that it decided to shield: block it, from
	// whatever it was doing on the ground (as long as it can shield).
	switch cpu.state {
	case .Approach, .Space, .Retreat, .Punish:
		if cpu.watching && cpu.will_shield && can_shield(me) && attack_threatens(opponent, me, THREAT_MARGIN) {
			cpu_set_state(cpu, .Block)
		}
	case .Attack, .Block, .Recover, .Hitstun:
	}

	// The opponent missed (or is stuck landing): go and hit them, if it
	// decided to and they're close enough to reach in time.
	switch cpu.state {
	case .Approach, .Space, .Retreat:
		if ticks_left, open := opponent_open(opponent, settings.reaction_ticks); open && cpu.watching && cpu.will_punish {
			speed := max(me.character.stats.run_speed, 1)
			if f32(ticks_left) * speed > abs(dx) - settings.attack_range && abs(dy) < 100 {
				cpu_set_state(cpu, .Punish)
			}
		}
	case .Attack, .Block, .Punish, .Recover, .Hitstun:
	}

	switch cpu.state {
	case .Hitstun:
		// Hitstun just ended (the check above didn't return).
		cpu_set_state(cpu, .Approach)

	case .Approach:
		if cpu.entered {
			cpu.entered = false
			// Decide how to go in: stand still for a moment (lower levels),
			// or wait just outside the opponent's reach first.
			cpu.hesitate_left = 0
			if !cpu.committed && rand.float32() < settings.hesitate_chance {
				cpu.hesitate_left = 15 + int(rand.int31_max(30))
			}
			if !cpu.committed && rand.float32() < settings.spacing_chance {
				cpu_set_state(cpu, .Space)
				cpu.space_ticks = 20 + int(rand.int31_max(50))
				break
			}
			cpu.committed = true
		}
		if cpu.hesitate_left > 0 {
			cpu.hesitate_left -= 1
			break
		}
		// Going in with a jump: hop toward them from just outside their
		// reach, then the aerial comes out as it falls onto them.
		if cpu.jump_in && me.grounded && abs(dy) < 40 && abs(dx) < JUMP_IN_DISTANCE {
			cpu.jump_in = false
			cpu_jump(cpu, me, &input)
			input += {.Right} if dx > 0 else {.Left}
			break
		}

		in_range := abs(dx) < settings.attack_range && dy > -140 && dy < 60
		// Standing on a platform above it: climb up and fight there instead
		// of up-airing through the platform every time.
		if opponent.grounded && dy < -40 do in_range = false
		// Just below them in the air with a double jump left: use it to
		// land on their platform rather than attacking from the edge.
		if opponent.grounded && dy < 0 && !me.grounded && me.air_jumps_left > 0 do in_range = false
		if in_range {
			input += cpu_attack(cpu, me, dx, dy)
			break
		}
		input += cpu_move_toward(cpu, me, opponent, stage, settings, dx, dy)

	case .Space:
		// Wait just outside the opponent's reach, moving to keep that
		// distance, then go in. Only makes sense on the same level as them.
		if !me.grounded || !opponent.grounded || abs(dy) > 40 || cpu.state_ticks >= cpu.space_ticks {
			cpu.committed = true
			cpu.jump_in = rand.float32() < JUMP_IN_CHANCE
			cpu_set_state(cpu, .Approach)
			break
		}
		want := ground_reach(opponent, me) + settings.space_margin
		toward: f32 = 1 if dx > 0 else -1
		gap := abs(dx)
		if gap < want - 10 {
			input += steer(me, stage, -toward) // too close: back off
		} else if gap > want + 30 {
			input += steer(me, stage, toward)  // too far: walk closer
		}
		// Keep facing them while backing off is not possible on the ground
		// (walking turns you), so turn back toward them once in place.
		if gap >= want - 10 && gap <= want + 30 && (dx > 0) != (me.facing > 0) {
			input += {.Right} if dx > 0 else {.Left}
		}

	case .Attack:
		// The attack was pressed on entering this state. Keep facing it, and
		// wait until it has started (a slowed fighter can take a tick or
		// two), then finished.
		input += cpu.attack_dirs
		started := cpu.state_ticks > 2
		if started && me.state != .Attack {
			if rand.float32() < settings.aggression {
				cpu_set_state(cpu, .Approach)
			} else {
				cpu_set_state(cpu, .Retreat)
			}
		}

	case .Block:
		// Hold shield until the attack is over (or the shield is about to
		// break), then punish if it decided to.
		threat := opponent.state == .Attack && attack_threatens(opponent, me, THREAT_MARGIN)
		_, open := opponent_open(opponent, 0)
		if (threat && !open) || me.shieldstun_left > 0 {
			if me.shield_health > 8 || me.shieldstun_left > 0 do input += {.Shield}
			break
		}
		if cpu.will_punish && abs(dx) < settings.attack_range + 60 {
			cpu_set_state(cpu, .Punish)
		} else {
			cpu_set_state(cpu, .Approach)
		}

	case .Punish:
		// Rush in and attack as soon as it's in range. Gives up once the
		// opponent can act again.
		_, open := opponent_open(opponent, 0)
		if !open && opponent.state != .Attack {
			cpu_set_state(cpu, .Approach)
			break
		}
		if me.state == .Shield do break // let go of shield first (one tick)
		if abs(dx) < settings.attack_range && abs(dy) < 100 {
			input += cpu_attack(cpu, me, dx, dy)
			break
		}
		toward: f32 = 1 if dx > 0 else -1
		input += steer(me, stage, toward)
		if me.grounded && abs(dx) > 120 && me.dash_cooldown == 0 && room_ahead(me, stage, toward) > 150 {
			press(cpu, &input, .Dash)
		}

	case .Retreat:
		away: f32 = -1 if dx > 0 else 1
		input += steer(me, stage, away)
		if cpu.state_ticks >= settings.retreat_ticks {
			cpu_set_state(cpu, .Approach)
		}

	case .Recover:
		if me.grounded {
			cpu_set_state(cpu, .Approach)
			break
		}
		input += cpu_recover(cpu, me, stage, settings)
	}
	return input
}

// Which way to DI the launch it's about to get. At low damage it's a combo
// that matters, so it DIs away from the opponent to escape follow-ups (an
// up air juggle, say). At high damage it's a kill that matters, so it DIs
// whichever way points its launch most toward the middle of the stage.
CPU_SURVIVAL_DI_DAMAGE :: 60

cpu_di :: proc(me, opponent: Fighter, stage: Stage) -> Input {
	launch := me.vel
	if me.state == .Stunned {
		launch = me.stun_last_dir
		if length := linalg.length(me.stun_dir_total); length > 0.01 do launch = me.stun_dir_total / length
	}
	if linalg.length(launch) < 0.01 do return {}

	if me.damage < CPU_SURVIVAL_DI_DAMAGE {
		return {.Right} if me.pos.x >= opponent.pos.x else {.Left}
	}

	main := main_platform(stage)
	safe := Vec2{main.x + main.width / 2, main.y - 150}
	to_safe := linalg.normalize(safe - me.pos)
	choices := [?]Input{{.Left}, {.Right}, {.Up}, {.Down}, {.Left, .Up}, {.Right, .Up}, {.Left, .Down}, {.Right, .Down}}
	best: Input
	best_score := linalg.dot(linalg.normalize(launch), to_safe)
	for held in choices {
		bent := di_launch(launch, held, me.rules.di_max_degrees)
		if score := linalg.dot(linalg.normalize(bent), to_safe); score > best_score {
			best_score = score
			best = held
		}
	}
	return best
}

// Approach's movement: head for the opponent, or for a platform on the way
// up to them.
cpu_move_toward :: proc(cpu: ^Cpu, me, opponent: Fighter, stage: Stage, settings: Cpu_Settings, dx, dy: f32) -> Input {
	input: Input
	if me.grounded || cpu.target_is_opp || cpu.state_ticks == 0 {
		cpu.target, cpu.target_is_opp = waypoint(me, opponent, stage)
	}
	target := cpu.target
	tx := target.x - me.pos.x
	ty := target.y - me.pos.y // negative = target is above
	toward: f32 = 1 if tx > 0 else -1
	step: Input
	if abs(tx) > 10 do step = steer(me, stage, toward)
	input += step

	if me.grounded {
		if ty < -40 && abs(tx) < 150 {
			cpu_jump(cpu, me, &input) // target is above: jump (a full hop)
		} else if dy > 60 && on_soft_platform(me, stage) {
			input += {.Down} // opponent is below: drop through
		} else if abs(tx) > 10 && step == {} && on_soft_platform(me, stage) {
			// Stopped at the edge of a platform with the target past it (on
			// the other side platform, say): hop across. The main stage is
			// under every soft platform, so falling short is safe.
			cpu_jump(cpu, me, &input)
		} else if abs(dx) > settings.dash_distance && me.dash_cooldown == 0 && room_ahead(me, stage, toward) > 200 {
			press(cpu, &input, .Dash) // close the gap
		}
	} else if me.air_jumps_left > 0 {
		// Double jump once it starts falling, if still below the target.
		if me.vel.y > 0 && ty < -10 {
			press(cpu, &input, .Jump)
		}
	}
	return input
}

// Presses Jump (if it has been let go long enough) and holds it through the
// jump squat, longer if slowed, so it's a full hop.
cpu_jump :: proc(cpu: ^Cpu, me: Fighter, input: ^Input) {
	press(cpu, input, .Jump)
	if .Jump in input^ {
		cpu.jump_hold = int(f32(me.character.stats.jump_squat_frames) / me.time_scale) + 2
	}
}

// Off the stage: get back to the nearest edge. Lower recovery_skill waits
// longer before using the double jump (like a nervous player), but never so
// long that it can't make it back.
cpu_recover :: proc(cpu: ^Cpu, me: Fighter, stage: Stage, settings: Cpu_Settings) -> Input {
	input: Input
	main := main_platform(stage)
	// Head for the nearest point just inside the stage's edge. If it's
	// under the stage, go out past the nearest edge first.
	target_x := clamp(me.pos.x, main.x + EDGE_MARGIN, main.x + main.width - EDGE_MARGIN)
	if me.pos.y > main.y && target_x == me.pos.x {
		left_gap := me.pos.x - main.x
		right_gap := main.x + main.width - me.pos.x
		target_x = main.x - EDGE_MARGIN if left_gap < right_gap else main.x + main.width + EDGE_MARGIN
	}
	input += {.Right} if target_x > me.pos.x else {.Left}

	falling := me.vel.y > 0
	gap := abs(target_x - me.pos.x)
	// How far below the stage's top it lets itself fall before double
	// jumping: 40 px above the top at full skill, down to RECOVERY_LATE_MAX
	// below it at 0.
	// Only dawdles when close to the edge: far out, waiting would kill it.
	skill := clamp(settings.recovery_skill, 0, 1)
	if gap > RECOVERY_LATE_GAP do skill = 1
	jump_line := main.y - 40 + (1 - skill) * (RECOVERY_LATE_MAX + 40)
	if falling && me.pos.y > jump_line && me.air_jumps_left > 0 {
		press(cpu, &input, .Jump) // about to drop too low: double jump
	} else if me.pos.y < main.y - 10 && gap > 40 && me.air_dashes_left > 0 && me.dash_cooldown == 0 {
		press(cpu, &input, .Dash) // still above the stage's top: dash sideways toward it
	} else if falling && me.pos.y > main.y - 10 && me.air_jumps_left == 0 && me.air_dashes_left > 0 && me.dash_cooldown == 0 {
		// Below the top with the double jump used: air dash diagonally up
		// toward the stage.
		input += {.Up}
		press(cpu, &input, .Dash)
	}
	return input
}

// At recovery_skill 0 the CPU waits until it's this far below the stage's
// top before double jumping. Kept small enough that a double jump plus air
// dash still gets it back up.
RECOVERY_LATE_MAX :: 60
// ...but only when it's within this far of where it's heading.
RECOVERY_LATE_GAP :: 120
