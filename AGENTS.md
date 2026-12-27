# Project Guardrails: Packet Nightmare (Godot 4.8 / GDScript)

## Core Architecture Rules
1. **GDScript Only (Strict Typing):** Use Godot 4.8 GDScript with explicit static types on all variables, parameters, and return values (`var heat: float = 0.0`). Never use C# (must support WebGL export).
2. **Code-First UI & Nodes:** Keep `scenes/main.tscn` minimal (root `Node2D`, `Camera2D`, `WorldEnvironment` with Glow). Instantiate all graph nodes, `Line2D` edges, `Panel`s, and HUD elements procedurally in GDScript. Do NOT hand-edit complex `.tscn` hierarchies or invent resource UIDs.
3. **Strict Sim/View Decoupling:** Everything in `src/sim/` MUST inherit from `RefCounted` and have zero references to `Node`, `SceneTree`, or UI controls. `src/view/` reads state from `src/sim/` and emits input actions back to it.
4. **Zero Generated Art Assets:** Do not generate SVGs, PNGs, or image files. Build all visuals with `StyleBoxFlat`, `Line2D`, `Polygon2D`, `GPUParticles2D`, and bloom shaders.

## Mandatory Verification Loop
After every code change, run these commands via CLI and inspect stdout/stderr:
1. `godot --headless --import`
2. `godot --headless --fixed-fps 60 --quit-after 180`
3. If `tools/sim_balance.gd` exists: `godot --headless --script res://tools/sim_balance.gd`

**Build Failure Rule:** Godot often exits with code `0` even on runtime errors. You MUST scan output for `SCRIPT ERROR`, `Parse Error`, or `ERROR:`—any match is a failed build and must be fixed before finishing.