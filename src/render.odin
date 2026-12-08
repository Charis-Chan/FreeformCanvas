package main

import "core:fmt"
import rl "vendor:raylib"

// Pass 2: drawing only. Everything here reads the game; nothing changes it.
// The loaded assets (font, sprites) are passed in read-only too.

// Training-stage look: mid grey with a light grid.
BACKGROUND_COLOR    :: rl.Color{110, 110, 125, 255}
GRID_COLOR          :: rl.Color{200, 200, 208, 255}
GRID_SPACING        :: 48 // screen px = 16 art px at 3x
PLATFORM_COLOR      :: rl.Color{48, 48, 62, 255}
PLATFORM_EDGE_COLOR :: rl.Color{230, 230, 238, 255}
SOFT_PLATFORM_COLOR :: rl.Color{70, 70, 88, 255}
SOFT_EDGE_COLOR     :: rl.Color{200, 200, 215, 255}
HUD_PANEL_COLOR     :: rl.Color{20, 20, 28, 170}
TEXT_SHADOW_COLOR   :: rl.Color{0, 0, 0, 200}
HITBOX_COLOR        :: rl.Color{255, 60, 60, 140}
SWEETSPOT_COLOR     :: rl.Color{255, 230, 60, 170} // drawn over the hitbox
SLOW_TINT           :: rl.Color{140, 190, 255, 255} // slowed fighters are drawn bluish
SLOW_CLOCK_COLOR    :: rl.Color{110, 200, 255, 255}
BODY_BOX_COLOR      :: rl.Color{255, 255, 0, 160}

// Chosen to stay clear of Lucy's pink, teal, gold and dark purple.
// Provisional: change freely.
PLAYER_COLORS := [2]rl.Color {
	{70, 150, 255, 255}, // P1 blue
	{140, 220, 40, 255}, // P2 lime
}

STATE_LABELS := [Fighter_State]cstring {
	.Idle     = "idle",
	.Walk     = "walk",
	.Run      = "run",
	.Airborne = "air",
	.Dash     = "dash",
	.Attack   = "attack",
	.Hitstun  = "hitstun",
	.Stunned  = "stunned",
	.Run_Turnaround = "turnaround",
	.Jump_Squat    = "jump squat",
	.Landing       = "landing",
	.Shield        = "shield",
	.Shield_Broken = "shield break",
}

MOVE_LABELS := [Move]cstring {
	.Jab             = "JAB",
	.Side_Strong     = "SIDE STRONG",
	.Neutral_Special = "NEUTRAL SPECIAL",
	.Forward_Aerial  = "FORWARD AERIAL",
	.Up_Aerial       = "UP AERIAL",
	.Down_Aerial     = "DOWN AERIAL",
}

// Which animation each attack uses.
MOVE_ANIMS := [Move]Anim {
	.Jab             = .Jab,
	.Side_Strong     = .Side_Strong,
	.Neutral_Special = .Neutral_Special,
	.Forward_Aerial  = .Forward_Aerial,
	.Up_Aerial       = .Up_Aerial,
	.Down_Aerial     = .Down_Aerial,
}

TITLE_LABELS := [Title_Choice]cstring {
	.Vs_Cpu     = "VS CPU",
	.Versus     = "VERSUS",
	.Cpu_Vs_Cpu = "CPU VS CPU",
	.Controls   = "CONTROLS",
}

PAUSE_LABELS := [Pause_Choice]cstring {
	.Resume        = "RESUME",
	.Controls      = "CONTROLS",
	.Restart       = "RESTART MATCH",
	.Char_Select   = "CHARACTER SELECT",
	.Quit_To_Title = "QUIT TO TITLE",
}

RESULTS_LABELS := [Results_Choice]cstring {
	.Rematch     = "REMATCH",
	.Char_Select = "CHARACTER SELECT",
	.Title       = "TITLE",
}

// Shown on character select under each character's name.
CHARACTER_BLURBS := [Character_Id][2]cstring {
	.Lucy  = {"Fast: high run and air speed", "Stun: jab, neutral special, up air"},
	.David = {"Heavy: slower, falls faster", "Slow: jab, neutral special, up air"},
}

CPU_STATE_LABELS := [Cpu_State]cstring {
	.Approach = "APPROACH",
	.Space    = "SPACING",
	.Attack   = "ATTACK",
	.Block    = "BLOCK",
	.Punish   = "PUNISH",
	.Retreat  = "RETREAT",
	.Recover  = "RECOVER",
	.Hitstun  = "HITSTUN",
}

TEXT_SPACING :: 1

render :: proc(game: Game, assets: Assets) {
	rl.BeginDrawing()
	defer rl.EndDrawing()
	draw_background()

	switch game.state {
	case .Title:
		draw_text_centered(assets, "FREEFORM CANVAS", 240, 72, rl.RAYWHITE)
		for choice in Title_Choice {
			draw_menu_item(assets, TITLE_LABELS[choice], 360 + f32(int(choice)) * 44, choice == game.title_choice)
		}
		hint_y := 360 + f32(len(Title_Choice)) * 44 + 20
		draw_text_centered(assets, "W/S to choose, ENTER to select, ESC to quit", hint_y, 20, rl.RAYWHITE)
	case .Controls:
		draw_controls(game, assets)
	case .Char_Select:
		draw_char_select(game, assets)
	case .Match:
		draw_match(game, assets)
		if game.paused do draw_pause_menu(game, assets)
	case .Results:
		draw_results(game, assets)
	}

	if game.reload_message_left > 0 {
		color := rl.GREEN if game.reload_message_good else rl.RED
		draw_text_centered(assets, game.reload_message, 16, 22, color)
	}
}

draw_background :: proc() {
	rl.ClearBackground(BACKGROUND_COLOR)
	for x: i32 = 0; x < SCREEN_WIDTH; x += GRID_SPACING {
		rl.DrawLine(x, 0, x, SCREEN_HEIGHT, GRID_COLOR)
	}
	for y: i32 = 0; y < SCREEN_HEIGHT; y += GRID_SPACING {
		rl.DrawLine(0, y, SCREEN_WIDTH, y, GRID_COLOR)
	}
}

draw_match :: proc(game: Game, assets: Assets) {
	// Screenshake moves the stage and fighters (not the HUD), shrinking
	// as it runs out.
	shake: Vec2
	if game.shake_left > 0 {
		size := game.shake_strength * f32(game.shake_left) / f32(game.rules.shake_ticks)
		side: f32 = 1 if game.shake_left % 2 == 0 else -1
		shake = {side * size, -side * size * 0.6}
	}
	rl.BeginMode2D({offset = shake, zoom = 1})

	for p in game.stage.platforms {
		fill := SOFT_PLATFORM_COLOR if p.soft else PLATFORM_COLOR
		edge := SOFT_EDGE_COLOR if p.soft else PLATFORM_EDGE_COLOR
		rl.DrawRectangleRec(p.rect, fill)
		// Bright top line so the standing surface reads clearly.
		rl.DrawRectangleRec({p.rect.x, p.rect.y, p.rect.width, 3}, edge)
	}

	for f, i in game.fighters {
		draw_fighter(f, i, assets, game.show_boxes)
	}

	// Each CPU's current state above its tag, for showing the state machine
	// working (on with the F2 debug boxes).
	for f, i in game.fighters {
		if !is_cpu(game, i) || !game.show_boxes do continue
		label := rl.TextFormat("CPU: %s", CPU_STATE_LABELS[game.cpus[i].state])
		width := rl.MeasureTextEx(assets.font, label, 18, TEXT_SPACING).x
		draw_text(assets, label, f.pos.x - width / 2, fighter_body(f).y - 52, 18, rl.YELLOW)
	}

	rl.EndMode2D()

	// Tuning info (with F2): each player's combo on their own side (P1 left,
	// P2 right), and how much their last move has decayed.
	if game.show_boxes do for attacker, i in game.fighters {
		victim := game.fighters[1 - i]
		lines: [2]cstring
		if in_combo(victim) && victim.combo_hits >= 2 {
			lines[0] = rl.TextFormat("%d HITS", victim.combo_hits)
		}
		if attacker.decay_ticks > 0 && attacker.decay_count > 0 {
			lines[1] = rl.TextFormat("%s damage %.0f%%", MOVE_LABELS[attacker.decay_move], 100 * max(attacker.rules.decay_min, 1 - attacker.rules.decay_per_repeat * f32(attacker.decay_count)))
		}
		if lines[0] != nil {
			lines[0] = rl.TextFormat("%s  hitstun %.0f%%", lines[0], 100 * combo_hitstun_scale(victim))
		}
		for line, row in lines {
			if line == nil do continue
			size: f32 = 24 if row == 0 else 18
			width := rl.MeasureTextEx(assets.font, line, size, TEXT_SPACING).x
			x: f32 = 40 if i == 0 else SCREEN_WIDTH - 40 - width
			draw_text(assets, line, x, 260 + f32(row) * 30, size, PLAYER_COLORS[i])
		}
	}

	// HUD, on dark panels so it reads on the grey background.
	for f, i in game.fighters {
		x := f32(40 + i * 900)
		rl.DrawRectangleRec({x - 12, 592, 300, 110}, HUD_PANEL_COLOR)
		name := rl.TextFormat("%s %s", player_name(game, i), f.character.display_name)
		draw_text(assets, name, x, 600, 30, PLAYER_COLORS[i])
		draw_text(assets, rl.TextFormat("%.0f%%   stocks: %d", f.damage, f.stocks), x, 640, 22, rl.RAYWHITE)
		if f.state == .Stunned {
			draw_text(assets, "STUNNED", x, 670, 18, rl.YELLOW)
		} else if f.state == .Shield_Broken {
			draw_text(assets, "SHIELD BROKEN", x, 670, 18, rl.ORANGE)
		} else if f.slow_left > 0 {
			draw_text(assets, rl.TextFormat("SLOWED %.1fs", f32(f.slow_left) / TICK_RATE), x, 670, 18, rl.SKYBLUE)
		}
	}
	if game.show_boxes {
		draw_text_centered(assets, "F2: hide boxes   F5: reload data   (debug)", 694, 16, rl.RAYWHITE)
	} else {
		draw_text_centered(assets, "ESC: pause", 694, 16, rl.RAYWHITE)
	}
}

draw_fighter :: proc(f: Fighter, player: int, assets: Assets, show_boxes: bool) {
	color := PLAYER_COLORS[player]
	body := fighter_body(f)

	// A stunned fighter vibrates (only on screen: its real position is frozen).
	draw_pos := f.pos
	if f.state == .Stunned {
		draw_pos.x += 3 if (f.state_frame / 2) % 2 == 0 else -3
	}

	// Real art if this character has this animation, else the placeholder.
	// Real art is full colour, so it is drawn untinted (WHITE = no change),
	// except bluish while slowed.
	anim := fighter_anim(f)
	art := assets.character_sprites[f.character.id][anim]
	// Animations that can borrow another's art when theirs isn't drawn.
	if !rl.IsTextureValid(art.texture) {
		#partial switch anim {
		case .Dash_Back:   anim = .Dash      // use the forward dash
		case .Double_Jump: anim = .Jump_Rise // use the first jump
		}
		art = assets.character_sprites[f.character.id][anim]
	}
	slowed := f.slow_left > 0
	has_art := rl.IsTextureValid(art.texture)
	if has_art {
		draw_sprite(art, anim_frame(f, anim, art.frame_count), draw_pos, f.facing, SLOW_TINT if slowed else rl.WHITE)
	} else {
		draw_sprite(assets.fighter_sprite, 0, draw_pos, f.facing, SLOW_TINT if slowed else color)
	}

	if show_boxes {
		rl.DrawRectangleLinesEx(body, 2, BODY_BOX_COLOR)
		if box, active := attack_hitbox(f); active {
			rl.DrawRectangleRec(box, HITBOX_COLOR)
		}
		if sweet, has := attack_sweetspot(f); has {
			rl.DrawRectangleRec(sweet, SWEETSPOT_COLOR)
		}
		// Debug state label under the feet, out of the way of the tag.
		label := MOVE_LABELS[f.move] if f.state == .Attack else STATE_LABELS[f.state]
		width := rl.MeasureTextEx(assets.font, label, 16, TEXT_SPACING).x
		draw_text(assets, label, f.pos.x - width / 2, f.pos.y + 6, 16, rl.RAYWHITE)
	}
	// The placeholder has no dash pose, so a white outline marks the dash.
	// Real art shows the dash itself (and F2 labels the state).
	if f.state == .Dash && !has_art {
		rl.DrawRectangleLinesEx(body, 3, rl.RAYWHITE)
	}

	if f.state == .Shield do draw_shield(f, color)

	// P1 / P2 tag above the head, always on.
	tag := rl.TextFormat("P%d", player + 1)
	tag_width := rl.MeasureTextEx(assets.font, tag, 22, TEXT_SPACING).x
	draw_text(assets, tag, f.pos.x - tag_width / 2, body.y - 30, 22, color)

	// Slow: a small clock next to the tag that empties as the slow runs out.
	if slowed {
		center := Vec2{f.pos.x + tag_width / 2 + 16, body.y - 19}
		left := f32(f.slow_left) / f32(f.rules.slow_ticks)
		rl.DrawCircleV(center, 10, HUD_PANEL_COLOR)
		rl.DrawCircleSector(center, 8, -90, -90 + 360 * left, 32, SLOW_CLOCK_COLOR)
		rl.DrawCircleLinesV(center, 10, rl.RAYWHITE)
	}
}

// Crack lines for the shield bubble, as offsets from its centre in
// fractions of its radius. A weaker shield shows more of them.
SHIELD_CRACKS := [3][4]Vec2 {
	{{-0.15, -0.95}, {0.05, -0.55}, {-0.1, -0.25}, {0.15, 0.05}},
	{{0.9, -0.35}, {0.5, -0.15}, {0.6, 0.15}, {0.25, 0.3}},
	{{-0.85, 0.45}, {-0.45, 0.3}, {-0.5, 0.65}, {-0.15, 0.6}},
}

// A bubble around the fighter in their colour, cracking as it weakens.
draw_shield :: proc(f: Fighter, color: rl.Color) {
	body := fighter_body(f)
	center := Vec2{body.x + body.width / 2, body.y + body.height / 2}
	radius := body.height * 0.62
	rl.DrawCircleV(center, radius, {color.r, color.g, color.b, 70})
	rl.DrawCircleLinesV(center, radius, {color.r, color.g, color.b, 220})

	health := f.shield_health / f.rules.shield_max
	cracks := 0
	if health < 0.75 do cracks = 1
	if health < 0.5 do cracks = 2
	if health < 0.25 do cracks = 3
	for i in 0 ..< cracks {
		points := SHIELD_CRACKS[i]
		for j in 0 ..< len(points) - 1 {
			rl.DrawLineEx(center + points[j] * radius, center + points[j + 1] * radius, 2, rl.RAYWHITE)
		}
	}
}

// Which animation a fighter's current state shows.
fighter_anim :: proc(f: Fighter) -> Anim {
	switch f.state {
	case .Idle:     return .Idle
	case .Walk:     return .Walk
	case .Run:      return .Run
	case .Airborne:
		if f.vel.y >= 0 do return .Jump_Fall
		return .Double_Jump if f.double_jumped else .Jump_Rise
	case .Dash:
		// Straight back against your facing: dash_back. Up, down and
		// diagonal dashes use the forward dash.
		if f.dash_dir.y == 0 && f.dash_dir.x != f.facing do return .Dash_Back
		return .Dash
	case .Run_Turnaround: return .Run_Turnaround
	case .Attack:   return MOVE_ANIMS[f.move]
	case .Hitstun:  return .Hitstun
	case .Stunned:  return .Hitstun // the hitstun pose, vibrating (see draw_fighter)
	case .Jump_Squat, .Landing: return .Jump_Squat // the same crouch pose for both
	case .Shield:   return .Shield
	case .Shield_Broken: return .Hitstun
	}
	return .Idle
}

// Which art frame to show. Attacks follow their frame data: frame 0 during
// startup, frame 1 while the hitbox is active, the rest spread over recovery,
// so changing a move's timing in data never desyncs the art. Everything else
// loops at the animation's ticks_per_frame from the character file.
anim_frame :: proc(f: Fighter, anim: Anim, frame_count: i32) -> i32 {
	if frame_count <= 1 do return 0

	if f.state == .Attack {
		a := f.character.moves[f.move]
		t := f.state_frame
		if t < a.startup do return 0
		if t < a.startup + a.active || frame_count == 2 do return 1
		recovery_frames := int(frame_count) - 2
		into_recovery := t - a.startup - a.active
		frame := 2 + into_recovery * recovery_frames / max(a.recovery, 1)
		return i32(min(frame, int(frame_count) - 1))
	}

	ticks := f.character.animations[anim].ticks_per_frame
	if ticks <= 0 do ticks = DEFAULT_TICKS_PER_FRAME
	return i32((f.state_frame / ticks) % int(frame_count))
}

// Text with a small drop shadow so it reads on any background.
draw_text :: proc(assets: Assets, text: cstring, x, y, size: f32, color: rl.Color) {
	rl.DrawTextEx(assets.font, text, {x + 2, y + 2}, size, TEXT_SPACING, TEXT_SHADOW_COLOR)
	rl.DrawTextEx(assets.font, text, {x, y}, size, TEXT_SPACING, color)
}

draw_text_centered :: proc(assets: Assets, text: cstring, y, size: f32, color: rl.Color) {
	width := rl.MeasureTextEx(assets.font, text, size, TEXT_SPACING).x
	draw_text(assets, text, (SCREEN_WIDTH - width) / 2, y, size, color)
}

// Draws one frame of a sprite so its feet row lands on `feet` and its
// horizontal centre on feet.x, mirrored when the fighter faces the opposite
// way to the art. Rows below the feet row (down-aerial legs) hang below.
draw_sprite :: proc(s: Sprite, frame: i32, feet: Vec2, facing: f32, tint: rl.Color) {
	fw, fh := sprite_frame_size(s)
	source := rl.Rectangle{f32(frame) * fw, 0, fw, fh}
	art_facing: f32 = 1 if s.faces_right else -1
	if facing != art_facing do source.width = -fw // negative width = mirrored

	w, h := fw * s.scale, fh * s.scale
	top := feet.y - f32(s.feet_row + 1) * s.scale
	dest := rl.Rectangle{feet.x - w / 2, top, w, h}
	rl.DrawTexturePro(s.texture, source, dest, {0, 0}, 0, tint)
}

// ---------------------------------------------------------------------------
// Controls screen (from the title menu): each player's keys drawn as key
// caps, grouped by what they do.
// ---------------------------------------------------------------------------

KEY_CAP_COLOR     :: rl.Color{70, 70, 84, 255}
ATTACK_CAP_COLOR  :: rl.Color{50, 150, 80, 255}
SPECIAL_CAP_COLOR :: rl.Color{190, 55, 65, 255}
STRONG_CAP_COLOR  :: rl.Color{60, 85, 190, 255}

draw_controls :: proc(game: Game, assets: Assets) {
	// Header bar: title, then one tab per player in their colour.
	rl.DrawRectangleRec({0, 0, SCREEN_WIDTH, 72}, HUD_PANEL_COLOR)
	draw_text(assets, "CONTROLS", 40, 18, 38, rl.RAYWHITE)
	for i in 0 ..< 2 {
		tab := rl.Rectangle{f32(780 + i * 240), 13, 220, 46}
		c := PLAYER_COLORS[i]
		selected := i == game.controls_player
		rl.DrawRectangleRounded(tab, 0.3, 8, c if selected else rl.Color{c.r / 3, c.g / 3, c.b / 3, 255})
		if selected do rl.DrawRectangleRoundedLinesEx(tab, 0.3, 8, 3, rl.RAYWHITE)
		label := rl.TextFormat("P%d", i + 1)
		w := rl.MeasureTextEx(assets.font, label, 30, TEXT_SPACING).x
		draw_text(assets, label, tab.x + (tab.width - w) / 2, tab.y + 8, 30, rl.RAYWHITE)
	}

	b := game.bindings[game.controls_player]

	// Movement: the direction keys laid out like a keyboard, jump below.
	key_cap(assets, b[.Up], {200, 140}, 100, "UP", true, KEY_CAP_COLOR)
	key_cap(assets, b[.Left], {90, 240}, 100, "LEFT", false, KEY_CAP_COLOR)
	key_cap(assets, b[.Down], {200, 240}, 100, "DOWN", false, KEY_CAP_COLOR)
	key_cap(assets, b[.Right], {310, 240}, 100, "RIGHT", false, KEY_CAP_COLOR)
	key_cap(assets, b[.Jump], {90, 420}, 320, "JUMP", true, KEY_CAP_COLOR)

	// Attacks, colour-coded.
	key_cap(assets, b[.Attack], {520, 160}, 110, "ATTACK", true, ATTACK_CAP_COLOR)
	key_cap(assets, b[.Special], {650, 160}, 110, "SPECIAL", true, SPECIAL_CAP_COLOR)
	key_cap(assets, b[.Strong], {780, 160}, 110, "STRONG", true, STRONG_CAP_COLOR)

	// Defence and movement options.
	key_cap(assets, b[.Shield], {950, 160}, 130, "SHIELD", true, KEY_CAP_COLOR)
	key_cap(assets, b[.Dash], {1100, 160}, 130, "DASH", true, KEY_CAP_COLOR)

	// What's not obvious from the keys alone.
	notes := [?]cstring {
		"Double-tap left or right to run",
		"Tap jump for a short hop, hold it for a full jump",
		"Jump while shielding to jump out of it",
		"Right after Special, hold the other way to B-reverse",
		"In the air, Dash goes in 8 directions",
		"Hold up or down with Attack in the air for up / down aerials",
	}
	panel := rl.Rectangle{500, 330, 740, 250}
	rl.DrawRectangleRounded(panel, 0.08, 8, HUD_PANEL_COLOR)
	for note, i in notes {
		draw_text(assets, note, panel.x + 24, panel.y + 22 + f32(i) * 36, 22, rl.RAYWHITE)
	}

	draw_text_centered(assets, "A / D or LEFT / RIGHT: switch player     ENTER or ESC: back", 660, 20, rl.RAYWHITE)
}

// One key drawn as a raised key cap: a darker base under a coloured top,
// the key's name on it, and what it does above or below.
key_cap :: proc(assets: Assets, key: rl.KeyboardKey, pos: Vec2, width: f32, action: cstring, action_above: bool, color: rl.Color) {
	height: f32 = 70
	top := rl.Rectangle{pos.x, pos.y, width, height}
	base := rl.Rectangle{pos.x, pos.y + 8, width, height}
	dark := rl.Color{color.r / 2, color.g / 2, color.b / 2, 255}
	rl.DrawRectangleRounded(base, 0.25, 8, dark)
	rl.DrawRectangleRounded(top, 0.25, 8, color)
	rl.DrawRectangleRoundedLinesEx(top, 0.25, 8, 2, rl.Color{230, 230, 238, 160})

	name := key_name(key)
	// Single characters bigger, so small ones like "." and "," are readable.
	size: f32 = 40 if len(string(name)) == 1 else 22
	w := rl.MeasureTextEx(assets.font, name, size, TEXT_SPACING).x
	draw_text(assets, name, pos.x + (width - w) / 2, pos.y + (height - size) / 2, size, rl.RAYWHITE)

	aw := rl.MeasureTextEx(assets.font, action, 24, TEXT_SPACING).x
	ay := pos.y - 34 if action_above else pos.y + height + 16
	draw_text(assets, action, pos.x + (width - aw) / 2, ay, 24, rl.RAYWHITE)
}

// A key's name as printed on its key cap.
key_name :: proc(key: rl.KeyboardKey) -> cstring {
	#partial switch key {
	case .SPACE:         return "Space"
	case .LEFT_SHIFT:    return "L-Shift"
	case .RIGHT_SHIFT:   return "R-Shift"
	case .LEFT_CONTROL:  return "L-Ctrl"
	case .RIGHT_CONTROL: return "R-Ctrl"
	case .UP:            return "Up"
	case .DOWN:          return "Down"
	case .LEFT:          return "Left"
	case .RIGHT:         return "Right"
	case .PERIOD:        return "Period" // "." is too small to read on a key
	case .COMMA:         return "Comma"
	case .SLASH:         return "/"
	case .LEFT_BRACKET:  return "["
	case .RIGHT_BRACKET: return "]"
	case .SEMICOLON:     return ";"
	case .APOSTROPHE:    return "'"
	case .ENTER:         return "Enter"
	}
	if key >= .A && key <= .Z do return rl.TextFormat("%c", i32(key)) // letters: the key code is the letter
	return "?"
}


// ---------------------------------------------------------------------------
// Menus: character select, pause, results.
// ---------------------------------------------------------------------------

// "P1", "P2", or "CPU LV5" for a side the CPU plays.
player_name :: proc(game: Game, player: int) -> cstring {
	if is_cpu(game, player) do return rl.TextFormat("CPU LV%d", game.cpu_levels[player])
	return rl.TextFormat("P%d", player + 1)
}

// One line of a vertical menu, highlighted when selected.
draw_menu_item :: proc(assets: Assets, label: cstring, y: f32, selected: bool) {
	if selected {
		draw_text_centered(assets, rl.TextFormat("> %s <", label), y, 32, PLAYER_COLORS[0])
	} else {
		draw_text_centered(assets, label, y, 32, rl.RAYWHITE)
	}
}

// A character drawn large: their idle art, or the placeholder in the
// player's colour for a character with no art yet.
draw_portrait :: proc(assets: Assets, id: Character_Id, feet: Vec2, facing: f32, color: rl.Color) {
	art := assets.character_sprites[id][.Idle]
	if rl.IsTextureValid(art.texture) {
		art.scale *= 1.6
		draw_sprite(art, 0, feet, facing, rl.WHITE)
	} else {
		placeholder := assets.fighter_sprite
		placeholder.scale *= 1.6
		draw_sprite(placeholder, 0, feet, facing, color)
	}
}

draw_char_select :: proc(game: Game, assets: Assets) {
	rl.DrawRectangleRec({0, 0, SCREEN_WIDTH, 72}, HUD_PANEL_COLOR)
	draw_text(assets, "CHOOSE YOUR FIGHTER", 40, 18, 38, rl.RAYWHITE)
	mode: cstring
	switch game.mode {
	case .Vs_Cpu:     mode = TITLE_LABELS[.Vs_Cpu]
	case .Versus:     mode = TITLE_LABELS[.Versus]
	case .Cpu_Vs_Cpu: mode = TITLE_LABELS[.Cpu_Vs_Cpu]
	}
	mode_w := rl.MeasureTextEx(assets.font, mode, 30, TEXT_SPACING).x
	draw_text(assets, mode, SCREEN_WIDTH - 40 - mode_w, 22, 30, rl.RAYWHITE)

	for side in 0 ..< 2 {
		card := rl.Rectangle{f32(120 + side * 560), 100, 480, 480}
		color := PLAYER_COLORS[side]
		ready := game.ready[side]
		// With a CPU, the right card is only being picked once the left is ready.
		choosing := !ready && (game.mode == .Versus || side == 0 || game.ready[0])

		rl.DrawRectangleRounded(card, 0.06, 8, HUD_PANEL_COLOR)
		outline := color if choosing || ready else rl.Color{color.r / 2, color.g / 2, color.b / 2, 255}
		rl.DrawRectangleRoundedLinesEx(card, 0.06, 8, 4 if choosing else 2, outline)

		draw_text(assets, player_name(game, side), card.x + 24, card.y + 18, 32, color)

		id := game.picks[side]
		facing: f32 = 1 if side == 0 else -1
		draw_portrait(assets, id, {card.x + card.width / 2, card.y + 330}, facing, color)

		name := rl.TextFormat("%s", game.characters[id].display_name)
		if choosing do name = rl.TextFormat("<   %s   >", game.characters[id].display_name)
		name_w := rl.MeasureTextEx(assets.font, name, 40, TEXT_SPACING).x
		draw_text(assets, name, card.x + (card.width - name_w) / 2, card.y + 345, 40, rl.RAYWHITE)
		for line, row in CHARACTER_BLURBS[id] {
			w := rl.MeasureTextEx(assets.font, line, 20, TEXT_SPACING).x
			draw_text(assets, line, card.x + (card.width - w) / 2, card.y + 400 + f32(row) * 28, 20, rl.RAYWHITE)
		}

		if ready {
			banner := rl.Rectangle{card.x, card.y + 66, card.width, 60}
			rl.DrawRectangleRec(banner, {color.r, color.g, color.b, 220})
			w := rl.MeasureTextEx(assets.font, "READY", 48, TEXT_SPACING).x
			draw_text(assets, "READY", banner.x + (banner.width - w) / 2, banner.y + 6, 48, rl.RAYWHITE)
		}
	}

	help: cstring
	if game.mode == .Versus {
		help = "P1: A/D to pick, P to lock in, O to change     P2: arrows to pick, Comma to lock in, M to change"
	} else if game.mode == .Cpu_Vs_Cpu {
		help = "A/D to pick, W/S to change the level, P or ENTER to lock in, O to go back"
	} else if !game.ready[0] {
		help = "A/D to pick, P or ENTER to lock in"
	} else {
		help = "CPU: A/D to pick its character, W/S to change its level, P or ENTER to start, O to go back"
	}
	draw_text_centered(assets, help, 610, 20, rl.RAYWHITE)
	draw_text_centered(assets, "ESC: back to title", 650, 18, rl.RAYWHITE)
}

draw_pause_menu :: proc(game: Game, assets: Assets) {
	rl.DrawRectangleRec({0, 0, SCREEN_WIDTH, SCREEN_HEIGHT}, {0, 0, 0, 150})
	panel := rl.Rectangle{SCREEN_WIDTH / 2 - 300, 150, 600, 470}
	rl.DrawRectangleRounded(panel, 0.08, 8, {20, 20, 28, 235})
	draw_text_centered(assets, "PAUSED", 180, 56, rl.RAYWHITE)
	for choice in Pause_Choice {
		draw_menu_item(assets, PAUSE_LABELS[choice], 270 + f32(int(choice)) * 48, choice == game.pause_choice)
	}
	draw_text_centered(assets, "W/S to choose, ENTER to select, ESC to resume", 575, 20, rl.RAYWHITE)
}

draw_results :: proc(game: Game, assets: Assets) {
	w := game.winner
	winner := rl.TextFormat("%s WINS", player_name(game, w))
	draw_text_centered(assets, winner, 60, 64, PLAYER_COLORS[w])
	draw_text_centered(assets, rl.TextFormat("%s", game.fighters[w].character.display_name), 135, 30, rl.RAYWHITE)

	// One column per player: the winner's art and their numbers.
	rows := [?]cstring{"KOs", "Falls", "Damage dealt", "Damage taken", "Biggest combo"}
	for i in 0 ..< 2 {
		x := f32(200 + i * 560)
		color := PLAYER_COLORS[i]
		panel := rl.Rectangle{x - 40, 190, 440, 300}
		rl.DrawRectangleRounded(panel, 0.06, 8, HUD_PANEL_COLOR)
		if i == w do rl.DrawRectangleRoundedLinesEx(panel, 0.06, 8, 4, color)
		title := rl.TextFormat("%s %s", player_name(game, i), game.fighters[i].character.display_name)
		draw_text(assets, title, x, 205, 28, color)

		st := game.stats[i]
		// fmt.ctprintf, not rl.TextFormat: TextFormat reuses a few shared
		// buffers, so five at once overwrite each other. (main frees the
		// temp memory every frame.)
		values := [?]cstring {
			fmt.ctprintf("%d", st.kos),
			fmt.ctprintf("%d", st.falls),
			fmt.ctprintf("%.0f%%", st.damage_dealt),
			fmt.ctprintf("%.0f%%", st.damage_taken),
			fmt.ctprintf("%d hits", st.biggest_combo),
		}
		for label, row in rows {
			y := 260 + f32(row) * 42
			draw_text(assets, label, x, y, 24, rl.RAYWHITE)
			vw := rl.MeasureTextEx(assets.font, values[row], 24, TEXT_SPACING).x
			draw_text(assets, values[row], x + 360 - vw, y, 24, rl.RAYWHITE)
		}
	}

	for choice in Results_Choice {
		draw_menu_item(assets, RESULTS_LABELS[choice], 520 + f32(int(choice)) * 44, choice == game.results_choice)
	}
	draw_text_centered(assets, "W/S to choose, ENTER to select, ESC for title", 666, 18, rl.RAYWHITE)
}
