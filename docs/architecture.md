# Architecture

Freeform Canvas is written in Odin with raylib. All the code is in `src/`
(one package), the tuning values are in `data/` (JSON), and the art, sounds
and font are in `assets/`.

Two rules shape the code:

- **Data, not code, for tuning.** Every number a designer would change
  (character stats, frame data, knockback, rules, CPU levels, the stage) is
  in a JSON file, and F5 reloads them all while the game runs.
- **Update and render are separate.** The simulation runs at a fixed 60 ticks
  per second and is the only thing that changes the game. Rendering only reads
  it (`render` takes the game by value, so the compiler enforces this).

## Modules and data flow

```mermaid
flowchart TB
    MAIN["<b>main.odin</b><br/>window, fixed 60 Hz loop"]

    subgraph LOAD["1. Load: at startup (F5 reloads data/ only)"]
        direction LR
        FILES[("data/ JSON<br/>assets/ files")]
        DATAO["<b>data.odin</b><br/>rules, characters, CPU levels<br/>(checked, with error messages)"]
        STAGEO["<b>stage.odin</b><br/>platforms, blast zone, spawns"]
        ASSETSO["<b>assets.odin</b><br/>textures, sounds, font"]
        FILES --> DATAO & STAGEO & ASSETSO
    end

    subgraph SIM["2. Update: every 1/60 s tick"]
        GAME["<b>game.odin</b><br/>game states, menus, match loop,<br/>KOs and stats"]
        CPU["<b>cpu.odin</b><br/>CPU state machine"]
        FIGHTER["<b>fighter.odin</b><br/>input, movement,<br/>fighter state machine, attacks"]
        COMBAT["<b>combat.odin</b><br/>hits, damage, knockback, shields,<br/>stun, slow, combo rules"]
        GAME -->|"Input for CPU sides"| CPU
        GAME -->|"fighter_update"| FIGHTER
        GAME -->|"resolve_hits"| COMBAT
        COMBAT -->|"damage, launch,<br/>stun, slow"| FIGHTER
    end

    subgraph OUT["3. Output: once per screen frame, read-only"]
        direction LR
        RENDER["<b>render.odin</b><br/>stage, fighters, HUD, menus"]
        AUDIO["<b>assets.odin</b><br/>play_fighter_sounds"]
    end

    MAIN --> LOAD
    MAIN --> SIM
    MAIN --> OUT
    LOAD -->|"Game: rules, characters,<br/>stage, CPU config"| SIM
    LOAD -->|"Assets"| OUT
    SIM -->|"Game, by value"| OUT
```

| File | Responsibility |
|---|---|
| `main.odin` | Opens the window, finds the data files, runs the fixed-timestep loop |
| `game.odin` | The `Game` struct: game states (title, controls, character select, match, results), menus, the match loop, KOs and match stats, F2 / F5 |
| `fighter.odin` | One fighter: reading input, movement (walk, run, jumps, dashes, platforms), the fighter state machine, starting and cancelling attacks, hitboxes |
| `combat.odin` | What happens when hitboxes meet: hit detection, damage, knockback and DI, hitstop and screenshake, shields, Stun and Slow, combo scaling and attack decay, ground bounces |
| `cpu.odin` | The CPU opponent: decides which buttons to press, through the same `Input` a player uses |
| `data.odin` | Loads and checks the JSON files, with clear error messages |
| `stage.odin` | Loads the stage: platforms, blast zone, spawn points |
| `assets.odin` | Loads textures, sounds and the font once; plays sounds for each tick's events |
| `render.odin` | Draws everything; never changes the game |

## One frame

```mermaid
sequenceDiagram
    participant M as main loop
    participant G as game_update
    participant C as cpu_update
    participant F as fighter_update
    participant X as resolve_hits
    participant A as play_fighter_sounds
    participant R as render

    loop 0..n ticks, until the accumulated frame time is used up
        M->>G: one 1/60 s tick
        G->>G: menu keys, F2 / F5, pause
        opt in a match
            G->>C: CPU sides: buttons to press
            C-->>G: Input
            G->>F: each fighter, with its Input
            G->>X: hits between the two fighters
            G->>G: blast zone KOs, stats, screenshake
        end
    end
    M->>A: sounds for events this frame
    M->>R: draw (game passed by value)
```

The simulation always moves in whole 1/60 s ticks, so frame data (startup,
hitstun, dash length) means the same thing on any monitor. A slow frame runs
several ticks; a fast one may run none.

## Game states

```mermaid
stateDiagram-v2
    [*] --> Title
    Title --> Char_Select: VS CPU / VERSUS / CPU VS CPU
    Title --> Controls: CONTROLS
    Controls --> Title: Enter / Esc
    Char_Select --> Title: Esc
    Char_Select --> Match: both sides locked in
    Match --> Match: Esc pause, Restart
    Match --> Controls: pause, Controls
    Controls --> Match: Enter / Esc (from pause)
    Match --> Char_Select: pause, Character select
    Match --> Title: pause, Quit to title
    Match --> Results: a fighter loses their last stock
    Results --> Match: Rematch
    Results --> Char_Select: Character select
    Results --> Title: Title / Esc
    Title --> [*]: Esc
```

## Fighter states

Each fighter is a state machine (`Fighter_State` in `fighter.odin`). The
main paths:

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Walk
    Walk --> Run: double tap
    Run --> Run_Turnaround: reverse
    Run_Turnaround --> Run
    Idle --> Jump_Squat: Jump
    Walk --> Jump_Squat
    Run --> Jump_Squat
    Jump_Squat --> Airborne
    Airborne --> Landing: touch ground
    Landing --> Idle
    Idle --> Dash
    Airborne --> Dash: air dash
    Idle --> Attack
    Airborne --> Attack: aerial
    Attack --> Idle
    Attack --> Dash: cancel on hit
    Idle --> Shield: hold Shield
    Shield --> Idle: let go
    Shield --> Shield_Broken: shield runs out
    Shield_Broken --> Idle: lands
    Idle --> Hitstun: hit
    Airborne --> Hitstun: hit
    Hitstun --> Airborne
    Idle --> Stunned: Stun hit
    Airborne --> Stunned: Stun hit
    Stunned --> Hitstun: stun ends, launch
```

Any state can be hit; only the common ones are drawn. Slow isn't a state:
it halves the fighter's speed in whatever state it is in.

## CPU states

The CPU (`Cpu_State` in `cpu.odin`) only ever presses buttons; it obeys the
same rules as a player. Its states are Approach, Space, Attack, Block,
Punish, Retreat, Recover and Hitstun. The transitions and the reasoning
behind them are in [dev/cpu.md](dev/cpu.md).
