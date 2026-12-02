package main

import "core:encoding/json"
import "core:fmt"
import "core:os"

// Everything tunable lives in data/ and is loaded at startup (and on F5).
// The game reads these files with Odin's JSON parser, which accepts JSON5:
// comments and trailing commas are allowed.

RULES_FILE :: "data/rules.json"
CPU_FILE :: "data/cpu.json"

Character_Id :: enum {
	Lucy,  // Stun opener
	David, // Slow opener
}

CHARACTER_FILES := [Character_Id]string {
	.Lucy  = "data/characters/lucy.json",
	.David = "data/characters/david.json",
}

// Match-wide rules shared by every fighter.
Rules :: struct {
	starting_stocks:   int,
	double_tap_window: int, // ticks between two taps of a direction to start a run
	b_reverse_window:  int, // ticks after neutral special in which B-reverse works
	run_grace_ticks:   int, // a run keeps going this long with no direction held (keyboard key swaps)
	hitstun_per_knockback: f32,
	knockback_friction: f32,

	// Stun (Lucy's opener)
	stun_ticks:          int, // how long a stun hit freezes the victim
	stun_max_per_combo:  int, // stun hits allowed in one combo
	stun_cooldown_ticks: int, // after the last allowed stun, how long until stun works again

	// Anti-infinite
	combo_hitstun_decay: f32, // each hit after the first in a combo has this much less hitstun (0.1 = 10%)
	combo_hitstun_min:   f32, // hitstun never scales below this (0.4 = 40%)
	decay_window_ticks:  int, // landing the same move again within this many ticks decays it
	decay_per_repeat:    f32, // damage lost per repeat (0.15 = 15%)
	decay_min:           f32, // damage never decays below this (0.5 = 50%)

	// Ground bounce
	bounce_threshold:        f32, // victim damage (%) from which the bounce grows with knockback
	bounce_fixed_speed:      f32, // bounce speed below the threshold (and the minimum above it)
	bounce_knockback_factor: f32, // above the threshold: bounce speed = spike knockback x this

	// Hit feel
	hitstop_base:        f32, // ticks both fighters freeze on any hit...
	hitstop_per_damage:  f32, // ...plus this many per point of damage...
	hitstop_max:         f32, // ...up to this many
	hitstop_block_scale: f32, // blocked hits freeze this fraction as long

	// Getting hit
	di_max_degrees: f32,  // DI: most a held direction can bend a launch (held at right angles to it)
	refresh_on_hit: bool, // a real hit gives back the double jump and air dash
	shake_min_knockback: f32, // hits with less knockback don't shake the screen
	shake_per_knockback: f32, // shake size (pixels) per point of knockback...
	shake_max:           f32, // ...up to this many pixels (0 turns shake off)
	shake_ticks:         int, // how long a shake lasts
	shake_ko:            f32, // shake size on a KO
	shake_shield_break:  f32, // shake size when a shield breaks

	// Shield
	shield_max:               f32, // shield health when full (in damage blocked)
	shield_regen_per_tick:    f32, // health regained per tick while not shielding
	shield_hold_drain_per_tick: f32, // health lost per tick just from holding shield
	shield_damage_multiplier: f32, // shield health lost per point of blocked damage
	shieldstun_base:          f32, // ticks held in shield by any blocked hit...
	shieldstun_per_damage:    f32, // ...plus this many per point of damage
	shield_pushback:          f32, // sideways speed a blocked hit pushes the defender back
	shield_break_pop:         f32, // upward speed when the shield breaks
	shield_after_break:       f32, // fraction of shield_max it comes back with after breaking

	// Slow (David's opener)
	slow_scale:          f32, // victim's speed while slowed (0.5 = half speed)
	slow_ticks:          int, // how long Slow lasts
	slow_cooldown_ticks: int, // after Slow ends, how long until it can be applied again
}

// One character file: name, movement stats and every move's data.
Character_Data :: struct {
	id:           Character_Id, // set by the loader, not read from the file
	display_name: string,
	stats:        Fighter_Stats,
	moves:        [Move]Attack_Data,
	animations:   [Anim]Anim_Timing, // optional in the file; missing ones use DEFAULT_TICKS_PER_FRAME
}

// How long each art frame stays on screen, in game ticks (60 per second).
// Attacks ignore this: their frames follow startup / active / recovery.
Anim_Timing :: struct {
	ticks_per_frame: int,
}

DEFAULT_TICKS_PER_FRAME :: 8

// Reads a JSON file into `out`. Prints a message naming the file on failure.
load_json_file :: proc(path: string, out: ^$T) -> bool {
	data, read_err := os.read_entire_file(path, context.allocator)
	if read_err != nil {
		fmt.eprintln("Could not read", path, "-", read_err)
		return false
	}
	defer delete(data)

	if json_err := json.unmarshal(data, out); json_err != nil {
		// For syntax mistakes (missing comma, colon, quote) unmarshal only
		// says "Invalid_Data", so find the position ourselves.
		if line, column, found := find_json_syntax_error(data); found {
			fmt.eprintf("Could not parse %s - %v at line %d, column %d\n", path, json_err, line, column)
		} else {
			fmt.eprintln("Could not parse", path, "-", json_err)
		}
		return false
	}
	return true
}

// Parses `data` without converting it, to report where invalid JSON is.
find_json_syntax_error :: proc(data: []byte) -> (line, column: int, found: bool) {
	p := json.make_parser(data)
	value, err := json.parse_value(&p)
	json.destroy_value(value)
	if err == .None do return
	pos := p.curr_token.pos
	return pos.line, pos.column, true
}

load_rules :: proc(path: string) -> (rules: Rules, ok: bool) {
	if !load_json_file(path, &rules) do return
	if rules.starting_stocks < 1 {
		fmt.eprintln(path, "- starting_stocks must be at least 1")
		return
	}
	if rules.hitstun_per_knockback <= 0 || rules.knockback_friction <= 0{
		fmt.eprintln(path, "- hitstun_per_knockback and knockback must be above 0 (misspelled key?)")
		return
	}
	if rules.stun_ticks <= 0 || rules.stun_max_per_combo <= 0 || rules.slow_ticks <= 0 {
		fmt.eprintln(path, "- stun_ticks, stun_max_per_combo and slow_ticks must be above 0 (misspelled key?)")
		return
	}
	if rules.shield_max <= 0 || rules.shield_regen_per_tick <= 0 || rules.shield_hold_drain_per_tick <= 0 || rules.shield_damage_multiplier <= 0 || rules.shield_break_pop <= 0 {
		fmt.eprintln(path, "- shield_max, shield_regen_per_tick, shield_hold_drain_per_tick, shield_damage_multiplier and shield_break_pop must be above 0 (misspelled key?)")
		return
	}
	if rules.shield_after_break <= 0 || rules.shield_after_break > 1 {
		fmt.eprintln(path, "- shield_after_break must be above 0 and at most 1 (misspelled key?)")
		return
	}
	if rules.combo_hitstun_min <= 0 || rules.combo_hitstun_min > 1 || rules.decay_min <= 0 || rules.decay_min > 1 || rules.decay_window_ticks <= 0 {
		fmt.eprintln(path, "- combo_hitstun_min and decay_min must be above 0 and at most 1, decay_window_ticks above 0 (misspelled key?)")
		return
	}
	if rules.bounce_fixed_speed <= 0 || rules.bounce_knockback_factor <= 0 {
		fmt.eprintln(path, "- bounce_fixed_speed and bounce_knockback_factor must be above 0 (misspelled key?)")
		return
	}
	if rules.di_max_degrees < 0 || rules.di_max_degrees > 45 {
		fmt.eprintln(path, "- di_max_degrees must be between 0 and 45")
		return
	}
	if rules.hitstop_max < 0 || rules.hitstop_block_scale < 0 || rules.shake_max < 0 || rules.shake_ticks <= 0 {
		fmt.eprintln(path, "- hitstop and shake values can't be negative, and shake_ticks must be above 0 (misspelled key?)")
		return
	}
	if rules.slow_scale <= 0 || rules.slow_scale > 1 {
		fmt.eprintln(path, "- slow_scale must be above 0 and at most 1 (misspelled key?)")
		return
	}
	return rules, true
}

// The per-level lists in cpu.json, read as plain lists to check their
// length: a missing or short list would otherwise load as zeros without
// any error, quietly breaking the higher levels.
Cpu_Level_Lists :: struct {
	reaction_ticks, aggression, retreat_ticks, shield_chance, punish_chance,
	spacing_chance, hesitate_chance, recovery_skill, di_chance: []f32,
}

load_cpu_config :: proc(path: string) -> (c: Cpu_Config, ok: bool) {
	lists: Cpu_Level_Lists
	defer {
		delete(lists.reaction_ticks); delete(lists.aggression); delete(lists.retreat_ticks)
		delete(lists.shield_chance); delete(lists.punish_chance); delete(lists.spacing_chance)
		delete(lists.hesitate_chance); delete(lists.recovery_skill); delete(lists.di_chance)
	}
	if !load_json_file(path, &lists) do return
	lengths := [?]struct { name: string, count: int } {
		{"reaction_ticks", len(lists.reaction_ticks)},
		{"aggression", len(lists.aggression)},
		{"retreat_ticks", len(lists.retreat_ticks)},
		{"shield_chance", len(lists.shield_chance)},
		{"punish_chance", len(lists.punish_chance)},
		{"spacing_chance", len(lists.spacing_chance)},
		{"hesitate_chance", len(lists.hesitate_chance)},
		{"recovery_skill", len(lists.recovery_skill)},
		{"di_chance", len(lists.di_chance)},
	}
	for list in lengths {
		if list.count != CPU_LEVELS {
			fmt.eprintf("%s - %s has %d values; it needs %d, one per level (missing or misspelled?)\n", path, list.name, list.count, CPU_LEVELS)
			return
		}
	}

	if !load_json_file(path, &c) do return
	if c.default_level < 1 || c.default_level > CPU_LEVELS {
		fmt.eprintln(path, "- default_level must be between 1 and", CPU_LEVELS, "(misspelled key?)")
		return
	}
	if c.attack_range <= 0 || c.dash_distance <= 0 {
		fmt.eprintln(path, "- attack_range and dash_distance must be above 0 (misspelled key?)")
		return
	}
	// Each per-level list needs all its values: a short list leaves the
	// higher levels at 0, which would make the "hardest" levels the easiest.
	for level in 0 ..< CPU_LEVELS {
		if c.reaction_ticks[level] < 0 || c.reaction_ticks[level] > MAX_REACTION_TICKS {
			fmt.eprintln(path, "- reaction_ticks must be between 0 and", MAX_REACTION_TICKS)
			return
		}
		if c.retreat_ticks[level] <= 0 {
			fmt.eprintln(path, "- retreat_ticks must all be above 0")
			return
		}
		chances := [?]f32{c.aggression[level], c.shield_chance[level], c.punish_chance[level],
			c.spacing_chance[level], c.hesitate_chance[level], c.recovery_skill[level], c.di_chance[level]}
		for chance in chances {
			if chance < 0 || chance > 1 {
				fmt.eprintln(path, "- aggression, the chances and recovery_skill must be between 0 and 1")
				return
			}
		}
	}
	return c, true
}

load_character :: proc(path: string) -> (c: Character_Data, ok: bool) {
	if !load_json_file(path, &c) do return

	// The JSON parser silently ignores misspelled keys, leaving that field at
	// 0. Catch the zeros that would break the game outright.
	s := c.stats
	if s.size.x <= 0 || s.size.y <= 0 || s.gravity <= 0 || s.max_fall_speed <= 0 {
		fmt.eprintln(path, "- size, gravity and max_fall_speed must all be above 0 (misspelled key?)")
		free_character(&c)
		return
	}
	if s.run_turnaround_frames < 1 {
		fmt.eprintln(path, "- run_turnaround_frames must be at least 1 (misspelled key?)")
		free_character(&c)
		return
	}
	if s.jump_squat_frames < 1 || s.short_hop_velocity <= 0 {
		fmt.eprintln(path, "- jump_squat_frames must be at least 1 and short_hop_velocity above 0 (misspelled key?)")
		free_character(&c)
		return
	}
	for a, move in c.moves {
		if attack_total_frames(a) <= 0 {
			fmt.eprintln(path, "- move", move, "has no frames (missing from the file?)")
			free_character(&c)
			return
		}
		if a.sweetspot.hitbox.width < 0 || (a.sweetspot.hitbox.width > 0 && a.sweetspot.hitbox.height <= 0) {
			fmt.eprintln(path, "- move", move, "has a sweetspot hitbox with no size")
			free_character(&c)
			return
		}
		if a.travel_speed < 0 || (a.travel_speed > 0 && a.travel_stop_ticks < 1) {
			fmt.eprintln(path, "- move", move, "needs travel_speed of 0 or more, and travel_stop_ticks of at least 1 when it travels")
			free_character(&c)
			return
		}
	}
	return c, true
}

free_character :: proc(c: ^Character_Data) {
	delete(c.display_name)
	c.display_name = ""
}

load_all_characters :: proc() -> (chars: [Character_Id]Character_Data, ok: bool) {
	for path, id in CHARACTER_FILES {
		c, loaded := load_character(path)
		if !loaded {
			for &already in chars do free_character(&already)
			return
		}
		c.id = id
		chars[id] = c
	}
	return chars, true
}
