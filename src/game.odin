package main

import "core:fmt"
import rl "vendor:raylib"

Game_State :: enum {
	Title,
	Controls,    // the controls screen, from the title menu or the pause menu
	Char_Select, // both players pick a character (and the CPU's level)
	Match,       // includes the pause menu (see Game.paused)
	Results,
}

// The options on the title screen.
Title_Choice :: enum {
	Vs_Cpu,
	Versus,
	Cpu_Vs_Cpu,
	Controls,
}

// Chosen on the title screen.
Game_Mode :: enum {
	Vs_Cpu,     // player 2 is the CPU
	Versus,     // two players on one keyboard
	Cpu_Vs_Cpu, // both players are CPUs (to watch, or to demo the game)
}

// Whether a side is played by the CPU in the current mode.
is_cpu :: proc(g: Game, side: int) -> bool {
	switch g.mode {
	case .Vs_Cpu:     return side == 1
	case .Versus:     return false
	case .Cpu_Vs_Cpu: return true
	}
	return false
}

// The options on the pause menu.
Pause_Choice :: enum {
	Resume,
	Controls,
	Restart,
	Char_Select,
	Quit_To_Title,
}

// The options on the results screen.
Results_Choice :: enum {
	Rematch,
	Char_Select,
	Title,
}

// Each player's character when the game starts (changed on character select).
DEFAULT_PICKS :: [2]Character_Id{.Lucy, .David}

// A KO counts for the opponent if they hit you within this many ticks before
// you went past the blast zone; otherwise it's a fall (self-destruct).
KO_CREDIT_TICKS :: 240

// Per-player numbers for the results screen, for the whole match.
Match_Stats :: struct {
	kos:           int, // stocks taken from the opponent
	falls:         int, // stocks lost without the opponent's help
	damage_dealt:  f32,
	damage_taken:  f32,
	biggest_combo: int, // most hits landed in one combo
}

STAGE_FILE :: "data/stages/main.json"

RELOAD_MESSAGE_TICKS :: 120 // how long the F5 result stays on screen

Game :: struct {
	state:    Game_State,
	stage:    Stage,
	fighters: [2]Fighter,
	bindings: [2]Key_Bindings,
	winner:   int, // index into fighters, valid in .Results
	shake_left:     int, // ticks of screenshake remaining
	shake_strength: f32, // size of the current screenshake, in pixels
	mode:     Game_Mode,
	title_choice:    Title_Choice,
	controls_player: int,  // whose keys the controls screen shows (0 or 1)
	quit:            bool, // Esc on the title screen or in a match
	cpus:       [2]Cpu, // one per side; used for the sides is_cpu says are CPUs
	cpu_levels: [2]int, // 1..CPU_LEVELS, chosen on character select

	// Character select. In VS CPU, player 1 picks both characters: their
	// own, then (once ready) the CPU's and its level.
	picks:     [2]Character_Id,
	ready:     [2]bool,
	prev_select: [2]Input, // each player's buttons last tick, for presses

	// Pause menu (Esc in a match).
	paused:        bool,
	pause_choice:  Pause_Choice,
	controls_from_pause: bool, // the controls screen goes back to the pause menu

	// Results screen.
	results_choice: Results_Choice,
	stats:          [2]Match_Stats,
	last_hit_ticks: [2]int, // ticks since each fighter was last hit (for KO credit)

	// Loaded from data/ once at startup, replaced in place by F5.
	// Fighters point at these, so they always see the latest values.
	rules:      Rules,
	characters: [Character_Id]Character_Data,
	cpu_config: Cpu_Config,

	show_boxes: bool, // F2: draw body boxes and hitboxes over the sprites

	reload_message:      cstring,
	reload_message_good: bool,
	reload_message_left: int, // ticks until the message disappears

	// Menu keys are edge-detected per tick (see read_input in fighter.odin
	// for why we don't use rl.IsKeyPressed inside update).
	prev_confirm: bool,
	prev_reload:  bool,
	prev_boxes:   bool,
	prev_menu:    bool, // up/down on the menus
	prev_side:    bool, // left/right on the controls screen
	prev_back:    bool, // Esc
}

// Loads all data files. Returns ok = false if any of them is missing or
// broken; the file and the problem have already been printed by then.
game_init :: proc() -> (g: Game, ok: bool) {
	rules, rules_ok := load_rules(RULES_FILE)
	if !rules_ok do return
	g.rules = rules

	characters, chars_ok := load_all_characters()
	if !chars_ok do return
	g.characters = characters

	stage, stage_ok := load_stage(STAGE_FILE)
	if !stage_ok do return
	g.stage = stage

	cpu_config, cpu_ok := load_cpu_config(CPU_FILE)
	if !cpu_ok do return
	g.cpu_config = cpu_config
	g.cpu_levels = cpu_config.default_level
	g.picks = DEFAULT_PICKS

	g.state = .Title
	g.show_boxes = false // F2 turns the debug boxes and readouts on
	g.bindings = {P1_BINDINGS, P2_BINDINGS}
	return g, true
}

start_match :: proc(g: ^Game) {
	for i in 0 ..< 2 {
		character := &g.characters[g.picks[i]]
		facing: f32 = 1 if i == 0 else -1
		g.fighters[i] = fighter_make(character, &g.rules, g.stage.spawns[i], facing)
	}
	g.cpus = {{entered = true}, {entered = true}}
	g.shake_left = 0
	g.paused = false
	g.stats = {}
	g.last_hit_ticks = {KO_CREDIT_TICKS, KO_CREDIT_TICKS}
	g.state = .Match
}

open_char_select :: proc(g: ^Game) {
	g.ready = {}
	// Buttons already held (e.g. the key that opened this screen) don't count
	// as presses until they're let go.
	for i in 0 ..< 2 do g.prev_select[i] = read_input(g.bindings[i])
	g.state = .Char_Select
}

// F5: reread every data file. If anything fails to load, nothing is changed
// and the game keeps running on the old values.
reload_data :: proc(g: ^Game) {
	rules, rules_ok := load_rules(RULES_FILE)
	characters, chars_ok := load_all_characters()
	stage, stage_ok := load_stage(STAGE_FILE)
	cpu_config, cpu_ok := load_cpu_config(CPU_FILE)
	if !rules_ok || !chars_ok || !stage_ok || !cpu_ok {
		if chars_ok do for &c in characters do free_character(&c)
		if stage_ok do delete(stage.platforms)
		show_reload_message(g, "Reload FAILED - see console, kept old data", false)
		return
	}

	// Replace in place: fighters hold pointers to these exact variables.
	for &c in g.characters do free_character(&c)
	g.rules = rules
	g.characters = characters
	delete(g.stage.platforms)
	g.stage = stage
	g.cpu_config = cpu_config
	show_reload_message(g, "Data reloaded", true)
	fmt.println("Reloaded data files")
}

show_reload_message :: proc(g: ^Game, message: cstring, good: bool) {
	g.reload_message = message
	g.reload_message_good = good
	g.reload_message_left = RELOAD_MESSAGE_TICKS
}

// Pass 1: all game logic. No drawing happens here.
game_update :: proc(g: ^Game) {
	confirm := rl.IsKeyDown(.ENTER)
	confirm_pressed := confirm && !g.prev_confirm
	g.prev_confirm = confirm

	reload := rl.IsKeyDown(.F5)
	if reload && !g.prev_reload do reload_data(g)
	g.prev_reload = reload
	if g.reload_message_left > 0 do g.reload_message_left -= 1

	boxes := rl.IsKeyDown(.F2)
	if boxes && !g.prev_boxes do g.show_boxes = !g.show_boxes
	g.prev_boxes = boxes

	// Esc: back from menus, pauses a match, quits only from the title.
	back := rl.IsKeyDown(.ESCAPE)
	back_pressed := back && !g.prev_back
	g.prev_back = back

	// Up/down (W/S or arrows) moves through a menu.
	up := rl.IsKeyDown(.W) || rl.IsKeyDown(.UP)
	down := rl.IsKeyDown(.S) || rl.IsKeyDown(.DOWN)
	menu_step := 0
	if (up || down) && !g.prev_menu do menu_step = -1 if up else 1
	g.prev_menu = up || down

	switch g.state {
	case .Title:
		g.title_choice = cycle(g.title_choice, menu_step)
		if back_pressed do g.quit = true // the only place Esc quits the game
		if confirm_pressed {
			switch g.title_choice {
			case .Vs_Cpu:
				g.mode = .Vs_Cpu
				open_char_select(g)
			case .Versus:
				g.mode = .Versus
				open_char_select(g)
			case .Cpu_Vs_Cpu:
				g.mode = .Cpu_Vs_Cpu
				open_char_select(g)
			case .Controls:
				g.controls_player = 0
				g.controls_from_pause = false
				g.state = .Controls
			}
		}
	case .Controls:
		// Left/right (A/D or arrows) switches between P1's and P2's keys.
		side := rl.IsKeyDown(.A) || rl.IsKeyDown(.D) || rl.IsKeyDown(.LEFT) || rl.IsKeyDown(.RIGHT)
		if side && !g.prev_side do g.controls_player = 1 - g.controls_player
		g.prev_side = side
		if confirm_pressed || back_pressed {
			g.state = .Match if g.controls_from_pause else .Title
		}
	case .Char_Select:
		held := [2]Input{read_input(g.bindings[0]), read_input(g.bindings[1])}
		char_select_update(g, held, confirm_pressed, back_pressed)
	case .Match:
		if g.paused {
			g.pause_choice = cycle(g.pause_choice, menu_step)
			if back_pressed do g.paused = false // Esc again resumes
			if confirm_pressed {
				switch g.pause_choice {
				case .Resume:
					g.paused = false
				case .Controls:
					g.controls_player = 0
					g.controls_from_pause = true
					g.state = .Controls
				case .Restart:
					start_match(g)
				case .Char_Select:
					open_char_select(g)
				case .Quit_To_Title:
					g.state = .Title
				}
			}
		} else if back_pressed {
			g.paused = true
			g.pause_choice = .Resume
		} else {
			match_update(g)
		}
	case .Results:
		g.results_choice = cycle(g.results_choice, menu_step)
		if back_pressed do g.state = .Title
		if confirm_pressed {
			switch g.results_choice {
			case .Rematch:     start_match(g)
			case .Char_Select: open_char_select(g)
			case .Title:       g.state = .Title
			}
		}
	}
}

// Moves a menu choice up or down by `step`, wrapping around.
cycle :: proc(choice: $E, step: int) -> E {
	count := len(E)
	return E((int(choice) + step + count) % count)
}

// Character select: each player changes their pick with left/right and
// locks it in with their Attack key (player 1 can also use Enter); Special
// unlocks it. In VS CPU, player 1 then picks the CPU's character (left/right)
// and level (up/down) and confirms again to start. In CPU VS CPU, player 1
// does the same for both CPUs, left side first. Esc goes back to the
// title (or unlocks first, if anyone is locked in).
char_select_update :: proc(g: ^Game, held: [2]Input, confirm_pressed, back_pressed: bool) {
	pressed: [2]Input
	for i in 0 ..< 2 {
		pressed[i] = held[i] - g.prev_select[i]
		g.prev_select[i] = held[i]
	}
	if confirm_pressed do pressed[0] += {.Attack}

	if back_pressed {
		if g.ready[0] || g.ready[1] {
			g.ready = {}
		} else {
			g.state = .Title
		}
		return
	}

	// Who controls which side: with any CPU, player 1 does both (the right
	// side once the left one is locked in).
	one_picker := g.mode != .Versus
	controller := [2]int{0, 1}
	if one_picker do controller[1] = 0

	// Taken before either side changes, so one press can't lock in player
	// 1's pick and the CPU's at once.
	p1_was_ready := g.ready[0]
	for side in 0 ..< 2 {
		p := pressed[controller[side]]
		// With one picker, player 1's keys work on the right side only once
		// the left is locked in, and on the left side only until then.
		active := !one_picker || (side == 0) != p1_was_ready
		if !active do continue

		if .Special in p {
			if one_picker && side == 1 {
				g.ready[0] = false // back to changing the left pick
			} else {
				g.ready[side] = false
			}
			continue
		}
		if g.ready[side] do continue
		if .Left in p || .Right in p {
			step := -1 if .Left in p else 1
			g.picks[side] = cycle(g.picks[side], step)
		}
		if is_cpu(g^, side) && (.Up in p || .Down in p) {
			step := 1 if .Up in p else -1
			g.cpu_levels[side] = clamp(g.cpu_levels[side] + step, 1, CPU_LEVELS)
		}
		if .Attack in p do g.ready[side] = true
	}

	if g.ready[0] && g.ready[1] do start_match(g)
}

match_update :: proc(g: ^Game) {
	for &t in g.last_hit_ticks do t += 1
	for &f, i in g.fighters {
		input := read_input(g.bindings[i])
		if is_cpu(g^, i) {
			settings := cpu_settings(g.cpu_config, g.cpu_levels[i])
			input = cpu_update(&g.cpus[i], f, g.fighters[1 - i], g.stage, settings)
		}
		fighter_update(&f, input, g.stage)

		if !rl.CheckCollisionPointRec(f.pos, g.stage.blast_zone) {
			if g.last_hit_ticks[i] < KO_CREDIT_TICKS {
				g.stats[1 - i].kos += 1
			} else {
				g.stats[i].falls += 1
			}
			f.stocks -= 1
			f.events += {.KO}
			f.shake_request = max(f.shake_request, g.rules.shake_ko)
			if f.stocks <= 0 {
				g.winner = 1 - i
				g.results_choice = .Rematch
				g.state = .Results
				return
			}
			fighter_respawn(&f, g.stage.spawns[i])
		}
	}

	damage_before := [2]f32{g.fighters[0].damage, g.fighters[1].damage}
	resolve_hits(g)
	for f, i in g.fighters {
		taken := f.damage - damage_before[i]
		if taken > 0 {
			g.stats[i].damage_taken += taken
			g.stats[1 - i].damage_dealt += taken
		}
		if .Hit in f.events do g.last_hit_ticks[i] = 0
		g.stats[1 - i].biggest_combo = max(g.stats[1 - i].biggest_combo, f.combo_hits)
	}

	// Screenshake: the strongest request this tick starts a new shake if
	// it's bigger than what's left of the current one.
	if g.shake_left > 0 do g.shake_left -= 1
	for &f in g.fighters {
		if f.shake_request > 0 && g.rules.shake_max > 0 {
			current := g.shake_strength * f32(g.shake_left) / f32(g.rules.shake_ticks)
			if f.shake_request >= current {
				g.shake_strength = min(f.shake_request, g.rules.shake_max)
				g.shake_left = g.rules.shake_ticks
			}
		}
		f.shake_request = 0
	}
}
