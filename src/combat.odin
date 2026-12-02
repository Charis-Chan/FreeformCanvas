package main

import "core:math"
import "core:math/linalg"
import rl "vendor:raylib"

resolve_hits :: proc(g: ^Game){
    a, b := &g.fighters[0], &g.fighters[1]
    a_hits_b := attack_connects(a^, b^)
    b_hits_a := attack_connects(b^, a^)
    if a_hits_b do apply_hit(a, b)
    if b_hits_a do apply_hit(b, a)
}

attack_connects :: proc(attacker, victim: Fighter) -> bool {
    if attacker.hit_landed do return false
    box, active := attack_hitbox(attacker)
    if !active do return false
    body := fighter_body(victim)
    if sweet, has := attack_sweetspot(attacker); has && rl.CheckCollisionRecs(sweet, body) do return true
    return rl.CheckCollisionRecs(box, body)
}

// The move's values for this hit: the sweetspot's, if the sweetspot is
// touching the victim (it wins over the rest of the move).
hit_values :: proc(attacker, victim: Fighter) -> Attack_Data {
	a := attacker.character.moves[attacker.move]
	if sweet, has := attack_sweetspot(attacker); has && rl.CheckCollisionRecs(sweet, fighter_body(victim)) {
		s := a.sweetspot
		a.damage, a.base_knockback, a.knockback_growth, a.angle = s.damage, s.base_knockback, s.knockback_growth, s.angle
	}
	return a
}

apply_hit :: proc(attacker, victim: ^Fighter) {
	a := hit_values(attacker^, victim^)
	rules := attacker.rules
	attacker.hit_landed = true // each attack hits once

	if victim.state == .Shield {
		block_hit(attacker, victim, a)
		return
	}
	attacker.hit_confirmed = true // a real hit: the attack can now be cancelled
	set_hitstop(attacker, victim, a.damage, 1)

	// Getting hit gives back the double jump and air dash, so a fighter
	// knocked off after using them still has a way back.
	if rules.refresh_on_hit {
		victim.air_jumps_left = victim.character.stats.max_air_jumps
		victim.air_dashes_left = victim.character.stats.max_air_dashes
		victim.air_travel_used = false
	}

	// A combo is every hit landed while the victim is in hitstun or stunned;
	// a hit on a victim who could act starts a new one.
	if !in_combo(victim^) {
		victim.combo_hits = 0
		victim.stuns_this_combo = 0
		victim.bounced_moves = {}
	}
	victim.combo_hits += 1

	victim.damage += a.damage * decay_multiplier(attacker)

	// Knockback grows with the victim's damage (counted after this hit).
	// knockback_growth is the extra speed added per 100%.
	knockback := a.base_knockback + a.knockback_growth * victim.damage / 100

	// The angle is in degrees: 0 = straight forward (the way the attacker
	// faces), 90 = straight up, -90 = straight down. Screen y points down,
	// so the y part is negated.
	radians := a.angle * math.RAD_PER_DEG
	direction := Vec2{math.cos(radians) * attacker.facing, -math.sin(radians)}

	stuns := a.opener == .Stun && can_be_stunned(victim^)
	if stuns || victim.state == .Stunned {
		// Frozen: save this hit's launch for when the stun ends.
		if victim.state != .Stunned do victim.stun_dir_total = {}
		victim.stun_dir_total += direction
		victim.stun_last_dir = direction
	victim.stun_last_move = attacker.move
		victim.stun_knockback = knockback // only the last hit's strength counts
		if stuns {
			// A stun hit (re)starts the stun; other hits don't.
			victim.stun_left = rules.stun_ticks
			victim.stuns_this_combo += 1
			if victim.stuns_this_combo >= rules.stun_max_per_combo {
				victim.stun_cooldown = rules.stun_cooldown_ticks
			}
		}
		victim.vel = {}
		set_state(victim, .Stunned)
	} else {
		victim.vel = direction * knockback
		victim.hitstun_left = combo_hitstun(victim^, knockback)
		set_state(victim, .Hitstun)
		request_shake(victim, knockback)
		set_spike(victim, attacker.move, direction, knockback)
	}

	if a.opener == .Slow && victim.slow_left == 0 && victim.slow_cooldown == 0 {
		victim.slow_left = rules.slow_ticks
		victim.time_scale = rules.slow_scale
	}

	victim.events += {.Hit}
}

// A hit on a shield: no damage, no knockback, no Stun or Slow. The shield
// loses health instead, and the defender slides back and is held in shield
// for a moment. At 0 the shield breaks and pops the defender up.
block_hit :: proc(attacker, victim: ^Fighter, a: Attack_Data) {
	rules := victim.rules
	victim.shield_health -= a.damage * rules.shield_damage_multiplier
	set_hitstop(attacker, victim, a.damage, rules.hitstop_block_scale)
	if victim.shield_health <= 0 {
		break_shield(victim)
		return
	}
	away: f32 = 1 if victim.pos.x >= attacker.pos.x else -1
	victim.vel.x = away * rules.shield_pushback
	victim.shieldstun_left = int(rules.shieldstun_base + a.damage * rules.shieldstun_per_damage)
	victim.events += {.Blocked}
}

// The shield is out of health (from hits, or from being held too long):
// pop the fighter straight up with no control until they land.
break_shield :: proc(f: ^Fighter) {
	f.shield_health = f.rules.shield_max * f.rules.shield_after_break
	f.vel = {0, -f.rules.shield_break_pop}
	set_state(f, .Shield_Broken)
	f.events += {.Shield_Break}
	f.shake_request = max(f.shake_request, f.rules.shake_shield_break)
}

// Once per game tick. Holding shield wears it down, so it can't be held
// forever: it cracks as it goes and breaks when it runs out. It refills
// while not in use.
update_shield_health :: proc(f: ^Fighter) {
	switch f.state {
	case .Shield:
		f.shield_health -= f.rules.shield_hold_drain_per_tick
		if f.shield_health <= 0 do break_shield(f)
	case .Shield_Broken:
		// no refill until they've landed
	case .Idle, .Walk, .Run, .Run_Turnaround, .Airborne, .Dash, .Attack, .Hitstun, .Stunned, .Jump_Squat, .Landing:
		f.shield_health = min(f.shield_health + f.rules.shield_regen_per_tick, f.rules.shield_max)
	}
}

// Hitstop: both fighters freeze for a moment when a hit connects, longer
// for harder-hitting moves (scale 0.5 for a blocked hit).
set_hitstop :: proc(attacker, victim: ^Fighter, damage: f32, scale: f32) {
	rules := victim.rules
	ticks := int(min(rules.hitstop_max, rules.hitstop_base + damage * rules.hitstop_per_damage) * scale)
	attacker.hitstop_left = ticks
	victim.hitstop_left = ticks
}

// Hard hits shake the screen (more for harder hits); light ones don't.
request_shake :: proc(f: ^Fighter, knockback: f32) {
	rules := f.rules
	if knockback < rules.shake_min_knockback do return
	f.shake_request = max(f.shake_request, min(rules.shake_max, knockback * rules.shake_per_knockback))
}

// Stun only works up to stun_max_per_combo times in one combo, and not
// during the cooldown after that.
can_be_stunned :: proc(f: Fighter) -> bool {
	return f.stuns_this_combo < f.rules.stun_max_per_combo && f.stun_cooldown == 0
}

// The stun has run out: launch once, as hard as the last hit, in the
// average direction of every hit taken while stunned.
launch_after_stun :: proc(f: ^Fighter) {
	direction := f.stun_last_dir
	if length := linalg.length(f.stun_dir_total); length > 0.01 {
		direction = f.stun_dir_total / length
	}
	f.vel = direction * f.stun_knockback
	f.hitstun_left = combo_hitstun(f^, f.stun_knockback)
	set_state(f, .Hitstun)
	request_shake(f, f.stun_knockback)
	set_spike(f, f.stun_last_move, direction, f.stun_knockback)
}

// DI (directional influence): the direction a fighter holds as its hitstop
// ends (or as its stun ends) bends its launch by up to di_max_degrees. Held
// at right angles to the launch it bends the most; held along it (or
// nothing held), not at all. The speed stays the same.
apply_di :: proc(f: ^Fighter, held: Input) {
	f.vel = di_launch(f.vel, held, f.rules.di_max_degrees)
}

// The launch velocity `vel` after DI with `held`.
di_launch :: proc(vel: Vec2, held: Input, max_degrees: f32) -> Vec2 {
	d: Vec2
	if .Left in held do d.x -= 1
	if .Right in held do d.x += 1
	if .Up in held do d.y -= 1
	if .Down in held do d.y += 1
	speed := linalg.length(vel)
	if d == {} || speed < 0.01 || max_degrees <= 0 do return vel
	d = linalg.normalize(d)
	launch := vel / speed
	// How far the held direction is to one side of the launch: 1 or -1 at
	// right angles, 0 along it. The sign says which way to turn.
	side := launch.x * d.y - launch.y * d.x
	angle := max_degrees * side * math.RAD_PER_DEG
	c, s := math.cos(angle), math.sin(angle)
	return {vel.x * c - vel.y * s, vel.x * s + vel.y * c}
}

// Remembers a downward launch (a spike), for ground bounce.
set_spike :: proc(f: ^Fighter, move: Move, direction: Vec2, knockback: f32) {
	f.spiked = direction.y > 0
	f.spike_move = move
	f.spike_knockback = knockback
}

// Hit the ground or a platform while still in hitstun from a spike, and
// that move hasn't bounced this fighter yet in this combo.
should_ground_bounce :: proc(f: Fighter) -> bool {
	return f.state == .Hitstun && f.spiked && f.spike_move not_in f.bounced_moves
}

// Bounces back up: a fixed height below bounce_threshold damage, higher
// with the spike's knockback above it. Hitstun keeps counting (no reset).
ground_bounce :: proc(f: ^Fighter) {
	rules := f.rules
	speed := rules.bounce_fixed_speed
	if f.damage >= rules.bounce_threshold {
		speed = max(speed, f.spike_knockback * rules.bounce_knockback_factor)
	}
	f.vel.y = -speed
	f.grounded = false
	f.spiked = false
	f.bounced_moves += {f.spike_move}
	f.events += {.Hit}
}

// In hitstun or stunned: hits on this fighter are part of a combo.
in_combo :: proc(f: Fighter) -> bool {
	return f.state == .Hitstun || f.state == .Stunned
}

// Combo scaling: each hit after the first in a combo gives less hitstun
// (combo_hitstun_decay less per hit, down to combo_hitstun_min), so long
// combos get harder to keep going and eventually end.
combo_hitstun_scale :: proc(f: Fighter) -> f32 {
	return max(f.rules.combo_hitstun_min, 1 - f.rules.combo_hitstun_decay * f32(f.combo_hits - 1))
}

combo_hitstun :: proc(f: Fighter, knockback: f32) -> int {
	return int(knockback * f.rules.hitstun_per_knockback * combo_hitstun_scale(f))
}

// Attack decay: landing the same move again within decay_window_ticks of
// the last time does decay_per_repeat less damage each time (down to
// decay_min). Landing a different move, or waiting out the window, resets
// it. Returns this hit's damage multiplier.
decay_multiplier :: proc(attacker: ^Fighter) -> f32 {
	rules := attacker.rules
	if attacker.move == attacker.decay_move && attacker.decay_ticks > 0 {
		attacker.decay_count += 1
	} else {
		attacker.decay_move = attacker.move
		attacker.decay_count = 0
	}
	attacker.decay_ticks = rules.decay_window_ticks
	return max(rules.decay_min, 1 - rules.decay_per_repeat * f32(attacker.decay_count))
}

// Called once per game tick (real time, even for a slowed fighter).
update_opener_timers :: proc(f: ^Fighter) {
	// Slow runs out, then can't be applied again until its cooldown ends.
	if f.slow_left > 0 {
		f.slow_left -= 1
		if f.slow_left == 0 {
			f.time_scale = 1
			f.slow_cooldown = f.rules.slow_cooldown_ticks
		}
	} else if f.slow_cooldown > 0 {
		f.slow_cooldown -= 1
	}

	// The attack decay window runs out.
	if f.decay_ticks > 0 do f.decay_ticks -= 1
	// The stun cooldown counts down while not frozen (it's started in
	// fighter_step when a combo with a stun in it ends).
	if f.stun_cooldown > 0 && f.state != .Stunned do f.stun_cooldown -= 1
}
