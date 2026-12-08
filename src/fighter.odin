package main

import "core:math/linalg"
import rl "vendor:raylib"

Vec2 :: rl.Vector2

// ---------------------------------------------------------------------------
// Input
// ---------------------------------------------------------------------------

Button :: enum {
	Left, Right, Up, Down,
	Jump, Dash,
	Attack,  // jab on the ground, aerial in the air
	Special,
	Strong,
	Shield,
}

// The set of buttons held this tick. A fighter only ever sees this, never the
// keyboard, so a CPU opponent (CP4) can drive a fighter by filling one in.
Input :: bit_set[Button]
DIRECTIONS :: Input{.Left, .Right, .Up, .Down}

Key_Bindings :: [Button]rl.KeyboardKey

// Keys marked PROVISIONAL were not specified yet; change them freely.
P1_BINDINGS := Key_Bindings {
	.Left    = .A,
	.Right   = .D,
	.Up      = .W,
	.Down    = .S,
	.Jump    = .SPACE,
	.Dash    = .LEFT_SHIFT,
	.Attack  = .P,
	.Special = .O,
	.Strong  = .I,
	.Shield  = .LEFT_BRACKET,
}

// Player 2's keys in VERSUS (in the CPU modes the CPU presses its buttons).
// Uses keys that exist on laptop keyboards (no numpad).
P2_BINDINGS := Key_Bindings {
	.Left    = .LEFT,
	.Right   = .RIGHT,
	.Up      = .UP,
	.Down    = .DOWN,
	.Jump    = .RIGHT_SHIFT,
	.Dash    = .RIGHT_CONTROL,
	.Attack  = .COMMA,
	.Special = .M,
	.Strong  = .PERIOD,
	.Shield  = .SLASH,
}

// Reads which buttons are *held*. "Just pressed" is worked out per fighter
// step by comparing with the previous step's input. rl.IsKeyPressed can't be
// used here: with a fixed timestep a screen frame may run 0 or 2+ ticks, so
// a press would be missed or counted twice.
read_input :: proc(bindings: Key_Bindings) -> Input {
	input: Input
	for key, button in bindings {
		if rl.IsKeyDown(key) do input += {button}
	}
	return input
}

// ---------------------------------------------------------------------------
// Data: stats and moves (per character, shared by every fighter using them).
// The values live in data/characters/*.json; see data.odin.
// ---------------------------------------------------------------------------

// All speeds are in pixels per tick, gravity in pixels per tick^2.
Fighter_Stats :: struct {
	size:                 Vec2,
	walk_speed:           f32,
	run_speed:            f32,
	air_speed:            f32, // max horizontal speed while airborne
	air_accel:            f32,
	gravity:              f32,
	max_fall_speed:       f32,
	jump_velocity:        f32,
	double_jump_velocity: f32,
	max_air_jumps:        int,
	dash_speed:           f32,
	dash_frames:          int,
	dash_cooldown:        int, // ticks before you can dash again
	max_air_dashes:       int, // refreshed on landing
	jump_squat_frames:    int, // ticks crouching before leaving the ground
	short_hop_velocity:   f32, // jump speed if jump is let go during the jump squat
	landing_lag:          int, // ticks you can't act after landing from a jump
	run_turnaround_frames: int, // ticks of skid when reversing a run
	dash_dance_window:     int, // reversing within this many ticks of starting a run turns instantly (no skid)
}

Move :: enum {
	Jab,
	Side_Strong,
	Neutral_Special,
	Forward_Aerial,
	Up_Aerial,
	Down_Aerial,
}

// The combo openers from the GDD; each character's gimmick is attached to
// its moves as data.
Opener :: enum {
	None,
	Stun,
	Slow,
}

// One attack. Frame counts are in ticks. The hitbox is relative to the
// fighter's feet while facing right; it is mirrored when facing left
// (see the hitbox explanation in data/characters/lucy.json).
// Openers are not applied on hit yet.
Attack_Data :: struct {
	startup:          int,
	active:           int,
	recovery:         int,
	hitbox:           rl.Rectangle,
	damage:           f32,
	base_knockback:   f32,
	knockback_growth: f32,
	angle:			  f32,
	opener:           Opener,
	landing_lag:      int, // aerials only: ticks you can't act if you land during it
	cancel_into:      [Move]bool, // moves this one can be cancelled into once it has hit
	// A travelling attack (David's neutral special) moves the attacker
	// forward at travel_speed while its hitbox is active; 0 = it stays put.
	travel_speed:      f32,
	travel_stop_ticks: int, // on the ground: ticks to skid to a stop afterwards
	sweetspot:         Sweetspot,
}

// A second, smaller hitbox on a move (David's forward air fist, like
// Mario's). When it touches the victim, its values replace the move's own;
// anywhere else the move hits normally. A width of 0 means no sweetspot.
Sweetspot :: struct {
	hitbox:           rl.Rectangle,
	damage:           f32,
	base_knockback:   f32,
	knockback_growth: f32,
	angle:            f32,
}

attack_total_frames :: proc(a: Attack_Data) -> int {
	return a.startup + a.active + a.recovery
}

// Which move a button press means. Ground and air are separate tables: the
// same Attack button gives a jab on the ground and an aerial in the air.
is_aerial :: proc(move: Move) -> bool {
	return move == .Forward_Aerial || move == .Up_Aerial || move == .Down_Aerial
}

// `held` gives the direction (e.g. holding up in the air means up aerial);
// `pressed` gives which attack button was just pushed.
select_move :: proc(grounded: bool, pressed, held: Input) -> (move: Move, ok: bool) {
	if grounded {
		if .Attack in pressed do return .Jab, true
		if .Strong in pressed do return .Side_Strong, true
		if .Special in pressed do return .Neutral_Special, true
	} else {
		// Strong has no air version, so in the air it gives an aerial
		// instead of eating the input. No neutral/back aerial yet (stretch),
		// so anything that isn't up or down gives the forward aerial, in the
		// direction the fighter is facing.
		if .Attack in pressed || .Strong in pressed {
			if (.Up in held){
				return .Up_Aerial, true
			}else if (.Down in held){
				return .Down_Aerial, true
			}else {
				return .Forward_Aerial, true
			}
		}
		if .Special in pressed do return .Neutral_Special, true
	}
	return {}, false
}

// ---------------------------------------------------------------------------
// The fighter entity
// ---------------------------------------------------------------------------

Fighter_State :: enum {
	Idle,
	Walk,
	Run,
	Airborne,
	Dash,    // ground dash and air dash
	Attack,  // which one is in `move`
	Hitstun, // knocked back, can't act until hitstun_left runs out
	Stunned, // frozen in place by a Stun hit until stun_left runs out
	Run_Turnaround, // skidding after reversing a run; already facing the new way
	Jump_Squat,     // crouching before a jump: short hop or full hop decided at the end
	Landing,        // landing lag: can't act until landing_lag_left runs out
	Shield,         // holding shield on the ground
	Shield_Broken,  // shield broke: popped up, no control until landing
}

Fighter :: struct {
	character:   ^Character_Data, // shared, loaded from data/characters/
	rules:       ^Rules,          // shared, loaded from data/rules.json
	pos:         Vec2, // feet, horizontally centred
	vel:         Vec2,
	facing:      f32,  // +1 right, -1 left
	state:       Fighter_State,
	state_frame: int,  // ticks spent in the current state
	grounded:    bool,

	air_jumps_left:  int,
	air_dashes_left: int,
	double_jumped:   bool, // rising from a double jump (picks its sprite); cleared on any state change
	air_travel_used: bool, // used a travelling attack in this jump (refreshed on landing or when hit)
	dash_dir:        Vec2,
	dash_cooldown:   int,
	move:            Move,

	// Double-tap detection for running.
	tap_dir:   f32, // direction of the last tap: -1, 0 or +1
	tap_timer: int, // ticks left to tap the same direction again

	b_reversed: bool, // already B-reversed during the current attack
	run_grace:  int,  // ticks a run keeps going with no direction held (see .Run)
	hit_landed: bool,
	hit_confirmed: bool, // the current attack hit someone (not a shield): it can be cancelled
	hitstun_left: int,

	// Stun (Lucy's opener). While stunned, hits don't launch: their launch
	// directions are added up here, and the last hit's knockback is kept.
	// When the stun ends, the fighter is launched once with that knockback
	// in the average of those directions.
	stun_left:        int,  // ticks of stun remaining
	stun_dir_total:   Vec2, // sum of the saved launch directions
	stun_last_dir:    Vec2, // used if the saved directions cancel out
	stun_last_move:   Move, // the last hit's move (for ground bounce)
	stun_knockback:   f32,  // knockback of the last hit taken while stunned
	stuns_this_combo: int,  // stun hits taken in the current combo
	stun_cooldown:    int,  // ticks until this fighter can be stunned again

	// Combos (see in_combo): hits taken in the current combo, for scaling.
	combo_hits: int,

	// Ground bounce. Set when a hit launches this fighter downward (a
	// spike); if it reaches the ground or a platform still in hitstun, it
	// bounces back up, once per spiking move per combo.
	spiked:          bool,
	spike_move:      Move,
	spike_knockback: f32,
	bounced_moves:   bit_set[Move], // moves that already bounced it this combo

	// Attack decay, on the attacker: the move last landed, how many times
	// in a row, and ticks left before that stops counting.
	decay_move:  Move,
	decay_count: int,
	decay_ticks: int,

	// Shield. Hits on it take health off instead of hurting the fighter; at
	// 0 it breaks. It cracks visibly as it gets low, and refills while not
	// in use.
	shield_health:   f32,
	shieldstun_left: int, // ticks a blocked hit holds the fighter in shield

	landing_lag_left: int, // ticks of landing lag remaining

	// Hitstop: ticks both fighters freeze when a hit connects. Buttons
	// pressed during it still count afterwards.
	hitstop_left: int,
	// Screenshake this fighter's latest hit, shield break or KO asks for
	// (read and cleared by match_update).
	shake_request: f32,

	// Slow (David's opener), counted in real game ticks, not slowed ones.
	slow_left:     int, // ticks of slow remaining
	slow_cooldown: int, // ticks until this fighter can be slowed again


	damage: f32,
	stocks: int,

	// Per-fighter clock. 1 = normal, 0.5 = half speed (the Slow gimmick),
	// 0 = frozen (hitstop, later). The fighter simulates one step each time
	// time_accum reaches 1.
	time_scale: f32,
	time_accum: f32,

	prev_input: Input,
	// Every button (not direction) held on any tick since the last step. A
	// slowed fighter skips ticks, so a quick press on a skipped tick would
	// otherwise be lost.
	held_since_step: Input,

	// Things that happened this tick, for the audio pass to play sounds.
	// Cleared by play_fighter_sounds after it reads them.
	events: bit_set[Fighter_Event],
}

Fighter_Event :: enum {
	Jumped,
	Hit,
	Blocked,      // this fighter blocked a hit with its shield
	Shield_Break, // this fighter's shield broke
	KO,
}

fighter_make :: proc(character: ^Character_Data, rules: ^Rules, spawn: Vec2, facing: f32) -> Fighter {
	f := Fighter {
		character  = character,
		rules      = rules,
		facing     = facing,
		stocks     = rules.starting_stocks,
		time_scale = 1,
	}
	fighter_respawn(&f, spawn)
	return f
}

fighter_respawn :: proc(f: ^Fighter, spawn: Vec2) {
	f.pos = spawn
	f.vel = {}
	f.damage = 0
	f.grounded = false
	f.air_jumps_left = f.character.stats.max_air_jumps
	f.air_dashes_left = f.character.stats.max_air_dashes
	f.dash_cooldown = 0
	f.tap_timer = 0
	// A new stock starts with no openers on it.
	f.stun_left = 0
	f.stuns_this_combo = 0
	f.combo_hits = 0
	f.spiked = false
	f.bounced_moves = {}
	f.decay_count = 0
	f.decay_ticks = 0
	f.stun_cooldown = 0
	f.slow_left = 0
	f.slow_cooldown = 0
	f.time_scale = 1
	f.shield_health = f.rules.shield_max
	f.shieldstun_left = 0
	f.hitstop_left = 0
	set_state(f, .Airborne)
}

set_state :: proc(f: ^Fighter, state: Fighter_State) {
	if f.state != state {
		f.state = state
		f.state_frame = 0
		f.double_jumped = false
	}
}

// Called once per game tick. Runs 0, 1 or more steps depending on time_scale.
fighter_update :: proc(f: ^Fighter, input: Input, stage: Stage) {
	update_opener_timers(f)
	update_shield_health(f)
	f.held_since_step += input - DIRECTIONS
	if f.hitstop_left > 0 {
		f.hitstop_left -= 1 // frozen for the hit; presses are kept for after
		// DI: the direction held on the last frozen tick bends the launch.
		if f.hitstop_left == 0 && f.state == .Hitstun do apply_di(f, input & DIRECTIONS)
		return
	}
	f.time_accum += f.time_scale
	for f.time_accum >= 1 {
		f.time_accum -= 1
		// Buttons: anything pressed since the last step. Directions: only
		// what's held now (Left then Right would otherwise cancel out).
		fighter_step(f, f.held_since_step + input & DIRECTIONS, stage)
		f.held_since_step = {}
	}
}


// One frame of this fighter's own time.
fighter_step :: proc(f: ^Fighter, input: Input, stage: Stage) {
	s := &f.character.stats
	pressed := input - f.prev_input
	f.prev_input = input
	if f.dash_cooldown > 0 do f.dash_cooldown -= 1

	dir: f32
	if .Left in input do dir -= 1
	if .Right in input do dir += 1

	// A direction tapped twice in quick succession means "run".
	tap: f32
	if .Left in pressed do tap -= 1
	if .Right in pressed do tap += 1
	double_tapped := false
	if f.tap_timer > 0 do f.tap_timer -= 1
	if tap != 0 {
		double_tapped = f.tap_timer > 0 && tap == f.tap_dir
		f.tap_dir = tap
		f.tap_timer = f.rules.double_tap_window
	}

	switch f.state {
	case .Idle, .Walk, .Run:
		was_facing := f.facing
		reversing := f.state == .Run && dir == -was_facing
		if dir != 0 && !reversing do f.facing = dir
		keep_running := f.state == .Run && dir == was_facing
		// Swapping keys on a keyboard leaves a tick or two with no direction
		// (or both held). A run keeps going through that, so a quick
		// reverse still counts as reversing a run.
		coasting := f.state == .Run && dir == 0 && f.run_grace > 0

		if .Shield in input && f.shield_health > 0 {
			f.vel.x = 0
			set_state(f, .Shield)
		} else if try_start_attack(f, pressed, input) {
			// attack started
		} else if .Dash in pressed && f.dash_cooldown == 0 {
			start_dash(f, input)
		} else if .Jump in pressed {
			set_state(f, .Jump_Squat)
		} else if reversing && f.state_frame < s.dash_dance_window {
			// Dash dance: reversing right at the start of a run turns
			// instantly, and the run starts over the other way.
			f.facing = dir
			f.vel.x = dir * s.run_speed
			f.state_frame = 0
			f.run_grace = f.rules.run_grace_ticks
		} else if reversing {
			// Run-turnaround: face the new way now, skid to a stop, then
			// keep running that way (see the Run_Turnaround case).
			f.facing = dir
			set_state(f, .Run_Turnaround)
		} else if coasting {
			f.run_grace -= 1 // keep the run's speed for a moment
		} else if dir == 0 {
			f.vel.x = 0
			set_state(f, .Idle)
		} else if keep_running || double_tapped {
			f.vel.x = dir * s.run_speed
			f.run_grace = f.rules.run_grace_ticks
			set_state(f, .Run)
		} else {
			f.vel.x = dir * s.walk_speed
			set_state(f, .Walk)
		}

	case .Airborne:
		// No turning in the air: facing stays as it was when you left the
		// ground. Holding the other way only drifts you backwards.
		if try_start_attack(f, pressed, input) {
			// attack started
		} else if .Dash in pressed && f.dash_cooldown == 0 && f.air_dashes_left > 0 {
			f.air_dashes_left -= 1
			start_dash(f, input)
		} else {
			if .Jump in pressed && f.air_jumps_left > 0 {
				f.air_jumps_left -= 1
				f.vel.y = -s.double_jump_velocity
				f.double_jumped = true
				// Holding a direction redirects you at full air speed, so a
				// double jump can turn a launch around (a recovery tool).
				if dir != 0 do f.vel.x = dir * s.air_speed
				f.events += {.Jumped}
			}
			air_drift(f, dir)
		}

	case .Dash:
		f.vel = f.dash_dir * s.dash_speed
		if f.state_frame >= s.dash_frames {
			f.vel = f.dash_dir * (s.walk_speed if f.grounded else s.air_speed)
			f.dash_cooldown = s.dash_cooldown
			set_state(f, .Idle if f.grounded else .Airborne)
		}

	case .Attack:
		// B-reverse: early in neutral special, holding the opposite
		// direction turns you around and flips your horizontal momentum.
		if f.move == .Neutral_Special && !f.b_reversed &&
		   f.state_frame <= f.rules.b_reverse_window && dir == -f.facing {
			f.facing = -f.facing
			f.vel.x = -f.vel.x
			f.b_reversed = true
		}

		if f.hit_confirmed && try_cancel(f, pressed, input) {
			break
		}

		a := f.character.moves[f.move]
		if a.travel_speed > 0 {
			travel_step(f, a, dir, stage)
		} else if f.grounded {
			f.vel.x = 0
		} else {
			air_drift(f, dir)
		}
		if f.state_frame >= attack_total_frames(a) {
			set_state(f, .Idle if f.grounded else .Airborne)
		}

	case .Hitstun:
		f.vel.x = move_toward(f.vel.x, 0, f.rules.knockback_friction)
		f.hitstun_left -= 1
		if f.hitstun_left <= 0{
			// The combo is over. If it stunned this fighter, stun can't be
			// used on it again until the cooldown runs out, so a new combo
			// can't open with a stun straight away.
			if f.stuns_this_combo > 0 do f.stun_cooldown = f.rules.stun_cooldown_ticks
			f.spiked = false
			set_state(f, .Idle if f.grounded else .Airborne)
		}

	case .Run_Turnaround:
		f.vel.x = move_toward(f.vel.x, 0, s.run_speed / f32(s.run_turnaround_frames))
		if .Jump in pressed {
			// Jumping out of the skid keeps the old momentum but faces the
			// new way: a reverse aerial rush.
			set_state(f, .Jump_Squat)
		} else if f.state_frame >= s.run_turnaround_frames {
			if dir == f.facing {
				f.vel.x = dir * s.run_speed // no new double-tap needed
				f.run_grace = f.rules.run_grace_ticks
				set_state(f, .Run)
			} else {
				f.vel.x = 0
				set_state(f, .Idle)
			}
		}

	case .Jump_Squat:
		// Crouch for a few ticks (keeping any running momentum). Still
		// holding jump at the end gives a full hop; let go for a short hop.
		if f.state_frame >= s.jump_squat_frames {
			f.vel.y = -(s.jump_velocity if .Jump in input else s.short_hop_velocity)
			f.events += {.Jumped}
			set_state(f, .Airborne)
		}

	case .Landing:
		// No control until the landing lag runs out.
		f.vel.x = 0
		f.landing_lag_left -= 1
		if f.landing_lag_left <= 0 do set_state(f, .Idle)

	case .Shield:
		// A blocked hit slides you back a little and holds you in shield.
		f.vel.x = move_toward(f.vel.x, 0, f.rules.knockback_friction)
		if f.shieldstun_left > 0 {
			f.shieldstun_left -= 1
		} else if .Jump in pressed {
			set_state(f, .Jump_Squat) // jump out of shield
		} else if .Shield not_in input {
			set_state(f, .Idle)
		}
		if !f.grounded do set_state(f, .Airborne) // pushed off an edge

	case .Shield_Broken:
		// Popped up with no control; you can act again once you land.
		if f.grounded && f.state_frame > 0 do set_state(f, .Idle)

	case .Stunned:
		// Frozen exactly where it was hit: no movement, no gravity.
		f.vel = {}
		f.stun_left -= 1
		if f.stun_left <= 0 {
			launch_after_stun(f)
			apply_di(f, input & DIRECTIONS) // DI works on the launch after a stun too
		}
	}

	// Physics. Dashes ignore gravity for their duration; stunned fighters
	// are frozen.
	if f.state != .Dash && f.state != .Stunned && !travel_hovering(f^) {
		if f.vel.y < s.max_fall_speed {
			f.vel.y = min(f.vel.y + s.gravity, s.max_fall_speed)
		} else if f.state != .Hitstun {
			f.vel.y = s.max_fall_speed
		}
		// In hitstun the cap doesn't cut a spike's launch speed: a fighter
		// knocked downward faster than max_fall_speed keeps that speed
		// (gravity alone still can't push anyone past the cap).
	}
	prev_feet_y := f.pos.y
	move_against_walls(f, stage)
	// Dropping through a thin platform takes a fresh press of Down, so
	// holding Down from before you landed (say, from a downward air dash)
	// doesn't drop you. Never in hitstun (no control) or during a dash.
	land_on_platforms(f, stage, prev_feet_y, drop_through = .Down in pressed && f.state != .Hitstun && f.state != .Dash)

	// Walked off an edge.
	if !f.grounded && (f.state == .Idle || f.state == .Walk || f.state == .Run || f.state == .Run_Turnaround || f.state == .Jump_Squat || f.state == .Landing) {
		set_state(f, .Airborne)
	}

	f.state_frame += 1
}

// Which way a dash goes: the held direction (in the air, including up, down
// and diagonals), or the facing direction if nothing is held. This does not
// turn the fighter, so in the air you can dash backwards while still facing
// forwards.
dash_direction :: proc(f: ^Fighter, input: Input) -> Vec2 {
	dir: Vec2
	if .Left in input do dir.x -= 1
	if .Right in input do dir.x += 1
	// In the air the dash goes in any of 8 directions (a recovery tool);
	// on the ground it stays sideways.
	if !f.grounded {
		if .Up in input do dir.y -= 1
		if .Down in input do dir.y += 1
	}
	if dir == {} do dir.x = f.facing
	return linalg.normalize(dir) // diagonals as fast as straight dashes
}

start_dash :: proc(f: ^Fighter, input: Input) {
	f.dash_dir = dash_direction(f, input)
	f.vel = f.dash_dir * f.character.stats.dash_speed
	set_state(f, .Dash)
}

try_start_attack :: proc(f: ^Fighter, pressed, held: Input) -> bool {
	move, ok := select_move(f.grounded, pressed, held)
	if !ok || !can_start_attack(f^, move) do return false
	start_attack(f, move)
	return true
}

// A travelling attack works once per jump in the air (it would fly forever
// otherwise); landing or getting hit gives it back.
can_start_attack :: proc(f: Fighter, move: Move) -> bool {
	travels := f.character.moves[move].travel_speed > 0
	return f.grounded || !travels || !f.air_travel_used
}

start_attack :: proc(f: ^Fighter, move: Move) {
	if !f.grounded && f.character.moves[move].travel_speed > 0 do f.air_travel_used = true
	f.move = move
	f.b_reversed = false
	f.hit_landed = false
	f.hit_confirmed = false
	f.state = .Attack
	f.state_frame = 0 // from the start, even when cancelling one attack into another
}

// Once an attack has hit someone, the rest of it can be cancelled: into a
// dash, or into one of the moves listed in its cancel_into (lighter into
// heavier, e.g. jab into side strong).
try_cancel :: proc(f: ^Fighter, pressed, held: Input) -> bool {
	if .Dash in pressed && f.dash_cooldown == 0 && (f.grounded || f.air_dashes_left > 0) {
		if !f.grounded do f.air_dashes_left -= 1
		start_dash(f, held)
		return true
	}
	next, ok := select_move(f.grounded, pressed, held)
	if ok && f.character.moves[f.move].cancel_into[next] && can_start_attack(f^, next) {
		start_attack(f, next)
		return true
	}
	return false
}

// A travelling attack: crouch during startup, streak forward at
// travel_speed while the hitbox is active, then skid to a stop on the
// ground (or drift in the air). In the air it hangs in place until the
// streak ends, so it goes straight sideways. On the ground it never slides
// off the platform's edge.
travel_step :: proc(f: ^Fighter, a: Attack_Data, dir: f32, stage: Stage) {
	t := f.state_frame
	switch {
	case t < a.startup:
		if f.grounded {
			f.vel.x = 0
		} else {
			f.vel = {}
		}
	case t < a.startup + a.active:
		f.vel.x = f.facing * a.travel_speed
		if !f.grounded do f.vel.y = 0
	case:
		if f.grounded {
			f.vel.x = move_toward(f.vel.x, 0, a.travel_speed / f32(max(a.travel_stop_ticks, 1)))
		} else {
			// Leaves the streak at normal air speed, not at full speed.
			air := f.character.stats.air_speed
			f.vel.x = clamp(f.vel.x, -air, air)
			air_drift(f, dir)
		}
	}
	if f.grounded do stop_at_edge(f, stage)
}

// In a travelling attack's startup or streak in the air: no gravity.
travel_hovering :: proc(f: Fighter) -> bool {
	if f.state != .Attack || f.grounded do return false
	a := f.character.moves[f.move]
	return a.travel_speed > 0 && f.state_frame < a.startup + a.active
}

// Keeps a grounded fighter's feet on the platform it's standing on: this
// tick's movement stops at the edge instead of carrying it off.
stop_at_edge :: proc(f: ^Fighter, stage: Stage) {
	for p in stage.platforms {
		r := p.rect
		if f.pos.y != r.y || f.pos.x < r.x || f.pos.x > r.x + r.width do continue
		next := clamp(f.pos.x + f.vel.x, r.x, r.x + r.width)
		f.vel.x = next - f.pos.x
		return
	}
}

air_drift :: proc(f: ^Fighter, dir: f32) {
	target := dir * f.character.stats.air_speed
	f.vel.x = move_toward(f.vel.x, target, f.character.stats.air_accel)
}

move_toward :: proc(current, target, step: f32) -> f32 {
	if current < target do return min(current + step, target)
	return max(current - step, target)
}

// Moves by the fighter's velocity, but solid (non-soft) platforms block it
// from the sides and from below: it stops against a wall or bumps its head.
// Moves sideways first, then up/down, so each can be blocked separately.
// Landing on top is handled by land_on_platforms.
move_against_walls :: proc(f: ^Fighter, stage: Stage) {
	half_w := f.character.stats.size.x / 2
	h := f.character.stats.size.y

	f.pos.x += f.vel.x
	for p in stage.platforms {
		if p.soft do continue
		r := p.rect
		// Strictly below the top, so standing on the platform isn't a wall.
		overlaps_y := f.pos.y > r.y && f.pos.y - h < r.y + r.height
		overlaps_x := f.pos.x + half_w > r.x && f.pos.x - half_w < r.x + r.width
		if !overlaps_y || !overlaps_x do continue
		if f.vel.x > 0 {
			f.pos.x = r.x - half_w // hit its left wall
		} else if f.vel.x < 0 {
			f.pos.x = r.x + r.width + half_w // hit its right wall
		}
		f.vel.x = 0
	}

	f.pos.y += f.vel.y
	if f.vel.y < 0 {
		for p in stage.platforms {
			if p.soft do continue
			r := p.rect
			overlaps_x := f.pos.x + half_w > r.x && f.pos.x - half_w < r.x + r.width
			head_inside := f.pos.y - h < r.y + r.height && f.pos.y > r.y + r.height
			if overlaps_x && head_inside {
				f.pos.y = r.y + r.height + h // bumped its head on the underside
				f.vel.y = 0
			}
		}
	}
}

// Lands the fighter on any platform whose top it crossed this step.
// Soft platforms are one-way (you can jump up through them and drop through
// them); the solid main platform's sides and underside are handled by
// move_against_walls.
land_on_platforms :: proc(f: ^Fighter, stage: Stage, prev_feet_y: f32, drop_through: bool) {
	was_grounded := f.grounded
	f.grounded = false
	if f.vel.y < 0 do return

	half_w := f.character.stats.size.x / 2
	for p in stage.platforms {
		if p.soft && drop_through do continue

		top := p.rect.y
		overlaps_x := f.pos.x + half_w > p.rect.x && f.pos.x - half_w < p.rect.x + p.rect.width
		if overlaps_x && prev_feet_y <= top && f.pos.y >= top {
			f.pos.y = top
			if should_ground_bounce(f^) {
				ground_bounce(f)
				return
			}
			f.vel.y = 0
			f.grounded = true
			break
		}
	}

	if f.grounded && !was_grounded {
		f.air_jumps_left = f.character.stats.max_air_jumps
		f.air_dashes_left = f.character.stats.max_air_dashes
		f.air_travel_used = false
		// Landing ends a jump or an aerial, with landing lag: a short one
		// after a jump, the move's own after an aerial.
		lag := -1
		if f.state == .Airborne || (f.state == .Dash && f.dash_dir.y > 0) do lag = f.character.stats.landing_lag
		if f.state == .Attack && is_aerial(f.move) do lag = f.character.moves[f.move].landing_lag
		if lag > 0 {
			f.landing_lag_left = lag
			set_state(f, .Landing)
		} else if lag == 0 {
			set_state(f, .Idle)
		}
	}
}

// ---------------------------------------------------------------------------
// Geometry helpers (pure functions: used by render now, collision later)
// ---------------------------------------------------------------------------

fighter_body :: proc(f: Fighter) -> rl.Rectangle {
	w, h := f.character.stats.size.x, f.character.stats.size.y
	return {f.pos.x - w / 2, f.pos.y - h, w, h}
}

// The current hitbox in world space, if the attack is in its active frames.
attack_hitbox :: proc(f: Fighter) -> (box: rl.Rectangle, active: bool) {
	if f.state != .Attack do return {}, false
	a := f.character.moves[f.move]
	if f.state_frame < a.startup || f.state_frame >= a.startup + a.active {
		return {}, false
	}

	return place_box(f, a.hitbox), true
}

// The current attack's sweetspot in world space, while the attack is active.
attack_sweetspot :: proc(f: Fighter) -> (box: rl.Rectangle, active: bool) {
	if _, on := attack_hitbox(f); !on do return {}, false
	s := f.character.moves[f.move].sweetspot
	if s.hitbox.width <= 0 do return {}, false
	return place_box(f, s.hitbox), true
}

// A box from move data (relative to the feet, x toward the facing) placed
// in the world.
place_box :: proc(f: Fighter, box: rl.Rectangle) -> rl.Rectangle {
	b := box
	b.x = f.pos.x + box.x if f.facing > 0 else f.pos.x - box.x - box.width
	b.y = f.pos.y + box.y
	return b
}
