package main

import rl "vendor:raylib"

SCREEN_WIDTH  :: 1280
SCREEN_HEIGHT :: 720

// The simulation always runs at exactly 60 ticks per second, no matter how
// fast the monitor refreshes. All frame data (startup, dash length, ...) is
// counted in these ticks.
TICK_RATE :: 60
TICK_DT   :: 1.0 / f32(TICK_RATE)

main :: proc() {
	rl.SetConfigFlags({.VSYNC_HINT})
	rl.InitWindow(SCREEN_WIDTH, SCREEN_HEIGHT, "Freeform Canvas")
	rl.SetExitKey(.KEY_NULL) // Esc is handled by the game (back in menus, pause in a match, quit on the title)
	defer rl.CloseWindow()
	rl.InitAudioDevice()
	defer rl.CloseAudioDevice()

	// All files are loaded by relative paths (assets/..., data/...). Started
	// from somewhere else (a shortcut, a file manager, another terminal
	// folder), look next to the game's own .exe instead.
	if !rl.DirectoryExists("assets") || !rl.DirectoryExists("data") {
		rl.ChangeDirectory(rl.GetApplicationDirectory())
	}
	if !rl.DirectoryExists("assets") || !rl.DirectoryExists("data") {
		show_start_error("The assets and data folders weren't found next to the game.", "Unzip the whole folder and keep them beside FreeformCanvas.exe.")
		return
	}

	// Loaded once here, shared with render and the audio pass, unloaded once
	// when main returns (defers run in reverse order: assets, audio, window).
	assets, assets_ok := assets_load()
	if !assets_ok {
		show_start_error("A file in the assets folder is missing or broken.", "Try unzipping the game again (odin run src prints which file).")
		return
	}
	defer assets_unload(&assets)

	// Data files. On failure the problem has been printed; don't run with
	// missing data.
	game, game_ok := game_init()
	if !game_ok {
		show_start_error("A file in the data folder is missing or broken.", "Try unzipping the game again (odin run src prints which file).")
		return
	}

	// Fixed-timestep loop:
	//   pass 1 (update) runs 0..n times per screen frame, always in TICK_DT steps
	//   audio pass plays sounds for what happened during those ticks
	//   pass 2 (render) runs once per screen frame and only reads the game
	accumulator: f32
	for !rl.WindowShouldClose() && !game.quit {
		// Clamp so a long hitch (dragging the window, a breakpoint) doesn't
		// make the game try to catch up on hundreds of ticks at once.
		accumulator += min(rl.GetFrameTime(), 0.25)
		for accumulator >= TICK_DT {
			game_update(&game)
			accumulator -= TICK_DT
		}

		play_fighter_sounds(&game, assets)

		// `game` and `assets` are passed by value: Odin parameters are
		// read-only, so the compiler guarantees render cannot change them.
		render(game, assets)

		// Text built with fmt.ctprintf this frame (see draw_results).
		free_all(context.temp_allocator)
	}
}

// Shown instead of the game when it can't start, so it doesn't just close
// without a word (the release build has no console to print to). Uses
// raylib's built-in font, since the game's own may be what's missing.
show_start_error :: proc(problem, fix: cstring) {
	for !rl.WindowShouldClose() && !rl.IsKeyPressed(.ESCAPE) && !rl.IsKeyPressed(.ENTER) {
		rl.BeginDrawing()
		rl.ClearBackground({30, 30, 38, 255})
		rl.DrawText("Freeform Canvas couldn't start", 60, 220, 40, rl.RAYWHITE)
		rl.DrawText(problem, 60, 300, 24, rl.RAYWHITE)
		rl.DrawText(fix, 60, 340, 24, rl.RAYWHITE)
		rl.DrawText("Press Esc to close.", 60, 420, 20, rl.GRAY)
		rl.EndDrawing()
	}
}
