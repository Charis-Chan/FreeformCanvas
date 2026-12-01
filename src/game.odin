package main

import "core:fmt"
import rl "vendor:raylib"

Game_State :: enum {
	Title,
	Controls, // the controls screen, from the title menu
	Match,
	Results,
}

// The options on the title screen.
Title_Choice :: enum {
	Vs_Cpu,
	Versus,
	Controls,
}

// Chosen on the title screen.
Game_Mode :: enum {
	Vs_Cpu, // player 2 is the CPU
	Versus, // two players on one keyboard
}

// Which character each player uses (character select screen comes later).
PLAYER_CHARACTERS := [2]Character_Id{.Lucy, .David}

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
	cpu:      Cpu, // drives player 2 in .Vs_Cpu
	cpu_level: int, // 1..CPU_LEVELS, chosen on the title screen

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
	prev_menu:    bool, // up/down on the title screen
	prev_side:    bool, // left/right on the controls screen and the CPU level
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
	g.cpu_level = cpu_config.default_level

	g.state = .Title
	g.show_boxes = true // on by default while collision is being built
	g.bindings = {P1_BINDINGS, P2_BINDINGS}
	return g, true
}

start_match :: proc(g: ^Game) {
	for i in 0 ..< 2 {
		character := &g.characters[PLAYER_CHARACTERS[i]]
		facing: f32 = 1 if i == 0 else -1
		g.fighters[i] = fighter_make(character, &g.rules, g.stage.spawns[i], facing)
	}
	g.cpu = {entered = true}
	g.shake_left = 0
	g.state = .Match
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

	// Esc goes back from the controls screen; anywhere else it quits.
	back := rl.IsKeyDown(.ESCAPE)
	back_pressed := back && !g.prev_back
	g.prev_back = back

	switch g.state {
	case .Title:
		// Up/down (W/S or arrows) moves through the options.
		up := rl.IsKeyDown(.W) || rl.IsKeyDown(.UP)
		down := rl.IsKeyDown(.S) || rl.IsKeyDown(.DOWN)
		if (up || down) && !g.prev_menu {
			count := len(Title_Choice)
			step := -1 if up else 1
			g.title_choice = Title_Choice((int(g.title_choice) + step + count) % count)
		}
		g.prev_menu = up || down
		// Left/right (A/D or arrows) on VS CPU changes the CPU's level.
		left := rl.IsKeyDown(.A) || rl.IsKeyDown(.LEFT)
		right := rl.IsKeyDown(.D) || rl.IsKeyDown(.RIGHT)
		if (left || right) && !g.prev_side && g.title_choice == .Vs_Cpu {
			step := -1 if left else 1
			g.cpu_level = clamp(g.cpu_level + step, 1, CPU_LEVELS)
		}
		g.prev_side = left || right
		if back_pressed do g.quit = true
		if confirm_pressed {
			switch g.title_choice {
			case .Vs_Cpu:
				g.mode = .Vs_Cpu
				start_match(g)
			case .Versus:
				g.mode = .Versus
				start_match(g)
			case .Controls:
				g.controls_player = 0
				g.state = .Controls
			}
		}
	case .Controls:
		// Left/right (A/D or arrows) switches between P1's and P2's keys.
		side := rl.IsKeyDown(.A) || rl.IsKeyDown(.D) || rl.IsKeyDown(.LEFT) || rl.IsKeyDown(.RIGHT)
		if side && !g.prev_side do g.controls_player = 1 - g.controls_player
		g.prev_side = side
		if confirm_pressed || back_pressed do g.state = .Title
	case .Match:
		if back_pressed do g.quit = true
		match_update(g)
	case .Results:
		if confirm_pressed do g.state = .Title
		if back_pressed do g.quit = true
	}
}

match_update :: proc(g: ^Game) {
	for &f, i in g.fighters {
		input := read_input(g.bindings[i])
		if i == 1 && g.mode == .Vs_Cpu {
			input = cpu_update(&g.cpu, f, g.fighters[0], g.stage, cpu_settings(g.cpu_config, g.cpu_level))
		}
		fighter_update(&f, input, g.stage)

		if !rl.CheckCollisionPointRec(f.pos, g.stage.blast_zone) {
			f.stocks -= 1
			f.events += {.KO}
			f.shake_request = max(f.shake_request, g.rules.shake_ko)
			if f.stocks <= 0 {
				g.winner = 1 - i
				g.state = .Results
				return
			}
			fighter_respawn(&f, g.stage.spawns[i])
		}
	}

	resolve_hits(g)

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
