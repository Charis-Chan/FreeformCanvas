# Scope

Locked for CP2 (Oct 2026). This decides **which features exist**. Numbers
(damage, knockback, frame data, timers) are tuning and keep changing through
CP5.

Rule: nothing moves from Stretch into Core without something of equal size
moving out. Stretch is only touched after Core is done and CP6 has passed.

## Core — must ship

| Area | Feature |
|---|---|
| Characters | 2 characters, built one at a time: **Character 1 = Stun opener**, **Character 2 = Slow opener** |
| Movement | Walk, run (double-tap), jump, double jump, ground dash, air dash (held direction, else facing). No turning in the air |
| Movement | Run-turnaround: reversing while running skids for a few frames, then keeps running the other way (no new double-tap) |
| Movement | Dash dancing: reversing in the first few frames of a run has no skid (window length is data; tuned by playtest) |
| Movement | Jump squat (a few frames before leaving the ground) + short hop (jump released during jump squat) vs full hop (held) |
| Movement | Reverse aerial rush: jumping during a run-turnaround keeps the old momentum but uses the new facing |
| Movement | Landing lag: a few frames you can't act after landing; longer when landing during an aerial (per move, in data). Shows the jump squat pose |
| Attacks (per character) | Jab, side strong, forward aerial, up aerial, down aerial, neutral special (with B-reverse) |
| Combat | Damage %, knockback that scales with damage, blast zones, stocks |
| Combat | Ground bounce: a fighter spiked into the ground or a platform while still in hitstun bounces up once per move (two different spike moves can each bounce once). Fixed bounce height below a damage threshold (data, ~20-30%), higher with knockback above it. Hitstun keeps counting (no reset). No dropping through platforms during hitstun |
| Combat | Hurtbox: one box per fighter (48 x 90, `size` in character data), not shaped to the art |
| Combo openers | Stun (with stun decay + cooldown), Slow (timer + cooldown) |
| Cancels | Attack → attack, attack → dash |
| Anti-infinite | Combo scaling (decreased hitstun for consecutive hits, providing an end to combos) + attack decay (using same attack repeatedly within a short window has decreased damage) |
| Defense | Shield (Rivals-style): ground only, cracks as it blocks hits and as it's held (breaks after about 4 s of holding), breaking pops you up with no control until you land; jump out of shield; blocked hits apply no Stun or Slow |
| Content | 1 stage (main platform solid, its walls running down into the bottom blast zone so there's no going under it; thin platforms one-way) |
| Modes | Versus (local), vs CPU |
| AI | CPU opponent (state machine; steering + recovery to stage); levels 1 to 10, picked on character select (reaction time, shielding, punishing misses, spacing, recovery) |

## Polish — needed to look "Steam ready"

| Feature |
|---|
| Hitstop, screenshake, hit sounds |
| Hurtbox size per state (e.g. shorter in jump squat), only if playtesting shows the single box feels wrong |
| Controller support |
| Pause menu |
| Character select screen |
| Consistent art style |
| Results screen |

## Stretch — only if ahead after CP6

| Area | Feature |
|---|---|
| Movement | Wall jump, wall slide |
| Stage | Platform spawner |
| Defense | Grabs, parries |
| Modes | Training mode |
| Options | Rebindable controls (change which key does what) |
| Attacks | Directional normals (up / down / forward) |
| Attacks | Directional specials (up / down / side) |
| Attacks | Up strong, down strong |
| Attacks | Neutral aerial, back aerial |
| Attacks | Dash attack |
| Movement | Grounded backdash (Street Fighter style): dashing away keeps your facing |
| Combat | Per-move hurtbox changes (e.g. an extended limb can be hit during a slow attack's startup) |
| AI | CPU combos: per-character follow-up routes in data (e.g. Lucy: jab → neutral special → side strong cancels; down air → ground bounce → up air), used when a hit lands instead of picking the next attack at random |

## After the game is done — side projects, not part of the course scope

| Area | Idea |
|---|---|
| AI | Train a CPU with reinforcement learning (self-play), for fun. The game logic already runs without a window, much faster than real time, so it can be the training environment. Needs: a Python training setup connected to the game, reward design, hours to days of training, and the trained network's weights exported and run in Odin. Only once frame data stops changing: any retuning means retraining. Keep the scripted CPU as the real opponent. |

## Controls

| Action | Player 1 | Player 2 (stand-in until CPU) |
|---|---|---|
| Move left / right | A / D | Left / Right arrow |
| Up / down (aim, drop through platforms) | W / S | Up / Down arrow |
| Run | Double-tap A or D | Double-tap Left or Right |
| Jump (tap = short hop, hold = full hop) | Space | Right Shift |
| Dash (held direction, else facing; doesn't turn you in the air) | Left Shift | Right Ctrl |
| Attack (jab on ground; in air: up aerial if holding up, down aerial if holding down, else forward aerial) | P | , (comma) |
| Special (hold the opposite direction right after pressing to B-reverse) | O | M |
| Strong (aerial in the air) | I | . (period) |
| Shield (hold, ground only; jump to jump out of it) | [ | / (slash) |
| Menus: confirm | Enter | Enter |
| Debug: toggle Slow on P2 | F1 | — |

## Changes

- Oct 6: Down aerial moved Stretch → Core (already implemented; covers below for edge-guarding). Back aerial added to Stretch.
- Oct 6: No turning in the air; air dash follows the held direction. B-reverse on neutral special added to Core (moves that knock the opponent behind you need a way to turn around mid-air to extend combos).
- Oct 19: Added run-turnaround, dash dancing, jump squat + short hop, and reverse aerial rush to Core. Nothing removed: judged essential to movement feel (short hops are needed for aerial combos; with air facing locked, ground facing before a jump decides every aerial). Frame counts live in character data. Built after collision (Oct 26).
- Oct 21: Hurtboxes stay boxes, not shaped to the sprites (pixel shapes feel unfair, tie balance to the art and cost days). One 48 x 90 box per fighter in Core; per-state sizes in Polish if playtesting needs it; per-move hurtboxes in Stretch.
- Oct 27: Added ground bounce to Core (gives down aerial an on-stage combo use). Nothing removed: small, and part of how knockback meets the stage. Raises the priority of combo scaling, since low-% bounce loops are the main infinite risk.
- Oct 28: Added landing lag to Core, built with jump squat + short hop. Nothing removed: small, and it makes aerial timing matter, which fits landing cancelling aerials during startup.
- Nov 25: Added a grounded backdash to Stretch (requested by the art chat, which is drawing a `dash_back` sprite for it).
- Nov 30: Shield designed Rivals-style (cracks instead of shrinking; a break pops you up until you land). P2's attack keys moved one key left (M , .) to make room for Shield on /; P1 shields with [.
- Nov 30: Main platform made solid on its sides and underside (fighters stop against it instead of passing through). Thin platforms stay one-way. No wall bounce.
- Nov 30: Combo scaling and attack decay built. A combo is now every hit landed while the victim is in hitstun or stunned, ending the moment they can act (replaces the half-second grace period; also used for Stun's 5-per-combo cap).
- Nov 30: Ground bounce built (as high as the victim's full jump, higher for very hard spikes; once per spiking move per combo; no drop-through in hitstun). Fighters in hitstun keep a spike's speed past max_fall_speed.
- Nov 30: Run-turnaround, dash dancing and reverse aerial rush built (a run keeps going for 5 ticks with no direction held, so keyboard key swaps still count as reversing; dash dance window 10 frames). Recovery: the air dash now goes in 8 directions (ground dash stays sideways); air speed raised (Lucy 5.5 -> 6, David 3.5 -> 4.5). Dash sprites: dash_back for a straight backward dash, dash otherwise.
- Nov 30: Cancels built: on hit only (not on a whiff or a shield), lighter into heavier per move in data (jab -> neutral special / side strong, neutral special -> side strong), and any attack into a dash.
- Dec 1: Stun cooldown now starts whenever a combo with a stun in it ends (not only after the 5th stun). Dropping through a thin platform needs a fresh press of Down while standing, so downward air dashes land on thin platforms.
- Dec 1: Hitstop (both fighters freeze briefly on a hit, longer for harder moves) and screenshake (hard hits, shield breaks, KOs) built, from Polish. Rebindable controls added to Stretch.
- Dec 1: In-game controls screen (from playtest 2): CONTROLS on the title menu shows each player's keys as key caps grouped like Super Smash Flash 2's controls menu (view only; rebinding stays in Stretch).
- Dec 1: CPU levels 1 to 10 (from playtest 1), picked on the title screen with A/D and shown in the HUD. The CPU now shields attacks it sees coming, punishes misses and blocked attacks, waits outside your reach before going in, and sometimes jumps in; how often, and how fast it reacts, depends on the level. Lower levels double jump later when close to the edge (never so late they fall).
- Dec 1: Lucy's side strong no longer stuns (playtest: stun too strong). It's her kill move, and with stun one side strong could chain into up to 5 more while the opponent was frozen. Her stun moves are now jab, neutral special and up aerial.
- Dec 1: Pause menu, character select and results screen built (from Polish). Esc pauses a match (Resume, Controls, Restart, Character select, Quit to title) and only quits from the title. Character select: both players pick Lucy or David side by side; in VS CPU player 1 also picks the CPU's character and level (the level moved here from the title screen). Results: winner, then each player's KOs, falls, damage dealt and taken, and biggest combo, with Rematch / Character select / Title. Debug boxes (F2) are now off by default.
- Dec 1: DI (from playtest: hard to drift out of up air juggles): holding a direction as a hit's freeze ends bends the launch by up to 15° (`di_max_degrees`), also on the launch after a stun; the CPU DIs by level (`di_chance`). Getting hit now gives back the double jump and air dash (`refresh_on_hit`, Rivals-style) to help recovery. Tried 22° DI first: with good DI, side strong almost stopped killing, because upward launches almost never reach the top blast zone. Lowering that zone isn't possible (an up air dash from the top platform reaches y -166, so players could KO themselves), so DI went to 15°.
- Dec 1: The main platform's walls now run down into the bottom blast zone (stage height 200 -> 780). The stage is drawn reaching the bottom of the screen, so the space under it was off screen; now there's no going under the stage.
- Dec 2: David's neutral special now travels (like Fox's side special): a launch crouch, then he streaks forward hitting anything he passes through, then skids to a stop. On the ground it stops at the platform's edge; in the air it goes straight sideways, once per jump (back on landing or when hit), with no helpless state. Starting values: 15 px/tick for 8 ticks (about 120 px plus the skid). His side strong became a Falcon Punch: startup 15 -> 28, damage 12 -> 18, base knockback 5 -> 8, growth 10 -> 13. Both to be tuned in game.
- Dec 2: David's forward air spikes with the fist, like Mario's in Smash Ultimate: a sweetspot (a second hitbox, drawn yellow with F2) at the bottom of the swing sends straight down (-80 degrees, 10 damage, knockback 5 + 11 growth); the rest of the move hits as before (forward and up). Startup 6 -> 12 so the spike can be seen coming. A spike onto the stage ground-bounces as usual.
- Dec 8: CPU VS CPU added to the title menu, for watching two CPUs fight (and for the demo): player 1 picks both characters and both levels on character select. Testing it found a CPU bug: a CPU on one side platform with its opponent on the other stood at the edge forever, since it never walks off a platform. It now hops across. Before the fix 4 of 20 CPU VS CPU matches never ended; after it, 71 of 72 ended, and the last was level 1 against level 1, which plays badly on purpose.
