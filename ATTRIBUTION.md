# Attribution

| asset (file) | source (URL) | author | licence | changes you made |
|---|---|---|---|---|
| raylib (library, via Odin `vendor:raylib`) | https://www.raylib.com | Ramon Santamaria (raysan5) and contributors | zlib | none |
| raylib default font (fallback only) | https://www.raylib.com | Ramon Santamaria (raysan5) and contributors | zlib | none |
| `assets/fonts/main.ttf` (Audiowide, used for all on-screen text) | https://fonts.google.com/specimen/Audiowide | Astigmatic | SIL Open Font License 1.1 | renamed to main.ttf |
| `assets/sounds/jump.ogg` (original: drop_001.ogg) | https://kenney.nl/assets/interface-sounds | Kenney (kenney.nl) | CC0 1.0 | renamed to jump.ogg |
| `assets/sounds/hit.ogg` (original: impactPunch_medium_001.ogg) | https://kenney.nl/assets/impact-sounds | Kenney (kenney.nl) | CC0 1.0 | renamed to hit.ogg |
| `assets/sounds/ko.ogg` (original: explosionCrunch_001.ogg) | https://kenney.nl/assets/sci-fi-sounds | Kenney (kenney.nl) | CC0 1.0 | renamed to ko.ogg |

## AI-generated assets

| asset (file) | tool + model | prompt (short) | hand edits |
|---|---|---|---|
| `src/main.odin` | Claude Code (Anthropic) | CP2 skeleton: fixed-timestep loop with update/render split; CP3: audio device, asset loading, audio pass, quit on missing data; Esc handled by the game instead of closing the window; frees per-frame temporary text memory | |
| `src/game.odin` | Claude Code (Anthropic) | CP2 skeleton: Title / Match / Results game states; CP3: loads data files at startup, F5 reload of all data; F2 debug box toggle; Collision (typed in by me from `docs/collision_guide.md`): runs hit checks every tick; CP4: VS CPU / VERSUS menu on the title screen, player 2's input from the CPU, loads data/cpu.json (F5 reloads it); Openers: removed the F1 Slow debug toggle; screenshake on hard hits, shield breaks and KOs; CONTROLS option on the title menu and the controls screen's keys, Esc goes back there and quits elsewhere; CPU level (1 to 10) chosen with A/D on VS CPU; character select (both players, VS CPU picks the CPU's character and level), pause menu (Esc), results screen with per-player match stats and Rematch / Character select / Title; debug boxes off by default | |
| `src/fighter.odin` | Claude Code (Anthropic) | Fighter entity as data (stats, moves, input), movement (walk, run, jump, double jump, ground/air dash), ground vs air attack selection, per-fighter time scale for Slow, air facing lock, held-direction air dash, B-reverse; CP3: reads stats/moves/rules from loaded data, sound events; Collision (typed in by me from `docs/collision_guide.md`): knockback angle per move, hitstun state, each attack hits once, Hit event; CP4: buttons held on ticks a slowed fighter skips still count (fixes lost CPU presses under Slow); Openers: Stunned state (frozen in place, launched when it ends), stun and slow fields, opener timers each game tick, respawn clears openers; Recovery: double jump redirects you toward the held direction; Shield: Shield button and keys, Shield and Shield_Broken states, jump out of shield; Jump squat (short hop if jump is let go), landing lag after jumps and aerials; solid walls and underside on the main platform; ground bounce on landing, spikes keep their speed in hitstun, no drop-through in hitstun; run-turnaround, dash dancing, reverse aerial rush (with a short run grace so keyboard key swaps count), 8-way air dash; cancels on hit (attack into a heavier attack, attack into dash); stun cooldown when a combo with a stun ends; dropping through thin platforms needs a fresh Down press; hitstop (freeze on hit, presses kept); DI read on the last tick of hitstop and at the end of a stun | Added a Down_Aerial (move, frame data, hitbox, selection); retuned Side_Strong, Neutral_Special frame data and Forward_Aerial hitbox; added hitbox explanation comment; changed the B_REVERSE_WINDOW (4->5) |
| `src/stage.odin` | Claude Code (Anthropic) | Stage and platform structs | `load_stage` is mine (see Original work) |
| `src/render.odin` | Claude Code (Anthropic) | All drawing, separate from game logic; CP3: loaded font, character names, F5 reload message; sprite drawing (feet anchored, mirrored by facing); real character art drawn untinted with placeholder fallback, animation frames from data; grey grid background, platform top edges, HUD panels and text shadows, P1/P2 tags above fighters; CP4: title mode menu, CPU state label (F2), CPU name in the HUD and "CPU WINS"; Openers: stun vibration and STUNNED in the HUD, slowed fighters tinted blue with a countdown clock; Shield: bubble in the player's colour that cracks as it weakens, SHIELD BROKEN in the HUD; jump squat and landing use the jump_squat sprite; F2 combo counter and attack decay readout per player; run_turnaround and dash_back sprites; screenshake (stage and fighters shake, HUD doesn't); controls screen: each player's keys as key caps (layout based on Super Smash Flash 2's controls menu, from my screenshot); CPU level on the title menu and in the HUD, new CPU state labels; character select cards, pause menu, results screen with stats, ESC: pause hint | Added a Down_Aerial label |
| `src/data.odin` | Claude Code (Anthropic) | CP3: loads rules and characters from JSON, error messages with line numbers; per-animation frame timing in character data; Collision (typed in by me from `docs/collision_guide.md`): hitstun and knockback friction rules with a zero check; CP4: loads data/cpu.json with checks; Openers: stun and slow rules with checks; Shield: shield rules with checks; checks for jump squat and short hop values; anti-infinite rules with checks; ground bounce rules with checks; check for run_turnaround_frames; run grace rule; hitstop and screenshake rules with checks; CPU levels: checks that every per-level list has 10 values; DI and refresh-on-hit rules with checks | |
| `src/assets.odin` | Claude Code (Anthropic) | CP3: Assets struct (font + sounds) loaded once, shared, unloaded once; audio pass; shared fighter sprite; per-character, per-animation sprite loading (64x64 frames, feet on row 51); dash_back animation; Collision (typed in by me from `docs/collision_guide.md`): hit sound, per-sound volume; Shield: hit sound on blocks and shield breaks | Changed sound paths to .ogg; changed sprite file naming to `<character>_<animation>.png` |
| `data/rules.json`, `data/characters/lucy.json` | Claude Code (Anthropic) | CP3: values moved from code into data files; idle frame timing; collision: hitstun and knockback friction rules; openers: stun and slow rules; shield rules; jump squat, short hop and landing lag values; combo scaling and attack decay rules; ground bounce rules; DI angle (15°, after testing 22°) and refresh on hit | Chose which moves stun (after playtesting, side strong no longer stuns); retuned Lucy's run_speed (8.5 -> 10) and air_speed (4.5 -> 5.5); knockback values and angles (starting values suggested by Claude Code); after playtesting, side strong and double jump retuned by Claude Code from kill-percentage tests; turnaround and dash dance values and Lucy's air speed 5.5 -> 6 by Claude Code; cancel lists (my choice of which moves) |
| `docs/scope.md` | Claude Code (Anthropic) | Core / polish / stretch scope table from my design decisions | Rewrote anti-infinite wording; moved down aerial to Core, added back aerial to Stretch; maintain the Changes log |
| `docs/tasks.md` | Claude Code (Anthropic) | CP3 task list with owners; code backlog | Keep the status column updated |
| `data/cpu.json` | Claude Code (Anthropic) | CP4: CPU tuning values (reaction time, attack range, aggression, retreat time, dash distance); per-level values for levels 1 to 10, tuned from simulated matches; DI chance per level | |
| `src/combat.odin` (openers, shield) | Claude Code (Anthropic) | Openers: Stun and Slow applied on hit, hits saved while stunned, one launch when the stun ends (last hit's knockback, averaged direction), 5 stuns per combo with a cooldown, Slow timer and cooldown; Shield: blocked hits (no damage, knockback or openers), pushback and block stun, shield break pop-up, shield refill, holding shield wears it down until it breaks; Anti-infinite: combos (hits while in hitstun or stun), combo hitstun scaling, attack decay; Ground bounce: spikes bounce off the ground and platforms once per move per combo; marks a hit as confirmed for cancels; hitstop length per hit and screenshake requests; DI (bends a launch by the held direction) and getting the double jump and air dash back on hit | |
| `docs/openers_guide.md` | Claude Code (Anthropic) | Explanation of the opener code, written from my decisions | |
| `docs/controls.md` | Claude Code (Anthropic) | How-to-play guide (goal, modes, controls, moves, Stun and Slow, debug keys) from the game's code | |
| `docs/playtest_feedback.md` | Claude Code (Anthropic) | Playtest feedback list, from my playtest notes | |
| `docs/cpu.md` | Claude Code (Anthropic) | CP4 write-up: CPU states, transitions and the movement justification, written from my decisions; levels, new states and test results | |
| `docs/cpu_guide.md` | Claude Code (Anthropic) | Explanation of the CPU opponent code (first version: the step-by-step CP4 typing guide; rewritten to explain the current CPU), written from my decisions | |
| `docs/collision_guide.md` | Claude Code (Anthropic) | Step-by-step guide with explained code for hit detection, damage, knockback angles and hitstun, written from my decisions | |
| `docs/sprite_spec.md` | Claude Code (Anthropic) | Sprite spec (canvas, feet line, files, animation list, draw order), written from my decisions | Changed the file naming to `<character>_<animation>.png` |
| `assets/sprites/lucy/lucy_dash.png` | Claude Code (Anthropic) | Lucy's forward dash (1 frame), built pixel by pixel from my run sprite (`lucy_run.png`): lower and further forward, hair and arms swept further back, back leg stretched out | Pose direction and revisions by me (thicker back leg) |
| `assets/sprites/lucy/lucy_dash_back.png` | Claude Code (Anthropic) | Lucy's backward dash (1 frame), built pixel by pixel from my walk sprite (`lucy_walk.png`): leaning back, hair blown forward, arms out straight, both legs thrown forward | Pose direction and revisions by me (hair forward, both legs forward, arms out) |
| `assets/sprites/lucy/lucy_jab.png` | Claude Code (Anthropic) | Lucy's jab (3 frames), built pixel by pixel from my walk sprite (`lucy_walk.png`): arm pulled back, a wrist flick that snaps an orange monowire straight out, then the arm coming back with no wire | Monowire for her stun attacks was my idea, inspired by Cyberpunk: Edgerunners (CD Projekt / Studio Trigger); orange = stun is my rule |
| `assets/sprites/lucy/lucy_neutral_special.png` | Claude Code (Anthropic) | Lucy's neutral special (3 frames), built pixel by pixel from my walk sprite: hand raised back, monowire swept in a wide arc in front, arm lowered with the wire gone on recovery | Monowire idea mine, inspired by Cyberpunk: Edgerunners |
| `assets/sprites/lucy/lucy_up_aerial.png` | Claude Code (Anthropic) | Lucy's up aerial (3 frames), built pixel by pixel from my jump rise sprite (`lucy_jump_rise.png`): arm thrown up with the monowire looping overhead, then the arm coming down with no wire | Monowire idea mine, inspired by Cyberpunk: Edgerunners |
| `assets/sprites/lucy/lucy_side_strong.png` | Claude Code (Anthropic) | Lucy's side strong (3 frames), built pixel by pixel from my walk sprite: knee chambered, side kick at chest height with a pale burst, knee folding back down | Changed from a punch to a kick (my decision); no monowire on attacks that don't stun (my decision) |
| `assets/sprites/lucy/lucy_forward_aerial.png` | Claude Code (Anthropic) | Lucy's forward aerial (3 frames), built pixel by pixel from my jump rise sprite: knee tucked, flying kick with a pale swipe, leg folding back in | No monowire on attacks that don't stun (my decision) |
| `assets/sprites/lucy/lucy_down_aerial.png` | Claude Code (Anthropic) | Lucy's down aerial (3 frames), built pixel by pixel from my jump rise sprite: knees up, both feet stomped straight down with a pale burst, legs pulled back up | No monowire on attacks that don't stun (my decision) |
| `repo.md` | Claude Code (Anthropic) | Reformatted file listing into a code block so line breaks render | Wrote/edited the file descriptions |

Design decisions (characters, openers, controls, which moves are core) are
mine; the AI wrote code to implement them. AI use was approved by the
professor.

## Code

Any code copied or adapted from somewhere other than an LLM (tutorials,
examples, templates), with the link.

None so far.

## Original work (made by me)

| file | what |
|---|---|
| `data/stages/main.json` | stage data, written by me; main platform's walls extended down into the blast zone by Claude Code (my decision) |
| `src/stage.odin` → `load_stage` | typed by me from an AI-provided, line-by-line explained example |
| `src/combat.odin` | hit detection and hit response, typed by me from an AI-provided, line-by-line explained example (`docs/collision_guide.md`); the opener code was written by Claude Code (see the AI table) |
| `src/cpu.odin` | CPU opponent (state machine, steering, waypoints, reaction delay), typed by me from an AI-provided, line-by-line explained example (`docs/cpu_guide.md`); changed by Claude Code so a stunned CPU, or one whose shield broke, waits like in hitstun; holds jump for full hops, lets go of buttons long enough for a slowed fighter, climbs onto a standing opponent's platform before attacking, and air dashes diagonally up to recover; levels 1 to 10 and the Space, Block and Punish states (shielding, punishing misses, spacing, jump-ins), late double jumps at low levels, DI by level, written by Claude Code from my choices (levels on the title screen, near-perfect level 10, recovery that scales without falling) |
| `data/characters/david.json` | David's stats and Slow moves, my design; knockback values and angles (starting values suggested by Claude Code); after playtesting, side strong and double jump retuned by Claude Code from kill-percentage tests; jump squat, short hop and landing lag values added by Claude Code; turnaround and dash dance values and air speed 3.5 -> 4.5 by Claude Code; cancel lists (my choice of which moves) |
| `assets/sprites/placeholder/hero.png` | placeholder fighter sprite, drawn by me |
| `assets/sprites/lucy/lucy_idle.png` | Lucy’s idle (2 frames), drawn by me. Character design is my own, inspired by Cyberpunk: Edgerunners (CD Projekt / Studio Trigger). Colours picked from cyberpunk palettes suggested by Claude Code (Anthropic) |
| `assets/sprites/lucy/lucy_walk.png` | Lucy’s walk (2 frames), drawn by me |
| `assets/sprites/lucy/lucy_run.png` | Lucy’s run (4 frames), drawn by me. Run style inspired by “Stickman Naruto Run Animation drawing practice #ninjarun” by ALKDR Animations, https://youtu.be/gFIHhML5BPA |
| `assets/sprites/lucy/lucy_jump_squat.png` | Lucy’s jump squat / landing (1 frame), drawn by me |
| `assets/sprites/lucy/lucy_jump_rise.png` | Lucy’s jump rise (1 frame), drawn by me |
| `assets/sprites/lucy/lucy_jump_fall.png` | Lucy’s jump fall (1 frame), drawn by me |

## Other

`CLAUDE.md` (instructions for the AI assistant): the first paragraph is a
prompt from a post I saw on Instagram (original author unknown); the last
line is mine.
