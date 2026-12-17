# Surf MVP — Engineering Rules

- **Engine**: Godot 4.3+ using GDScript (strictly Godot 4 syntax; never Godot 3 APIs).
- **Renderer**: Mobile (Vulkan), Landscape orientation, fixed 60Hz `_physics_process`.
- **Greybox First**: Primitive meshes only (CapsuleMesh surfer, BoxMesh board, vertex-colored ArrayMesh wave).
- **Wave Physics**: NEVER use physics collision shapes (`ConcavePolygonShape3D`) for the wave. Query `WaveSurface.sample(z, s, t)` for position, normal, slope, barrel state, and racetrack speed-ups.
- **Determinism**: All wave sections and physics must derive from `swell_seed` and elapsed `t` (zero `randf()` calls in physics) so 15Hz ghost replays stay 100% synchronized.
- **High Skill Ceiling**:
  - Timing-based compression pumping (spam or flat-shoulder wiggling adds drag).
  - Barrel roof-clip (`LIP_CLIP`) and foam-ball (`FOAM_BALL`) hazards with deep-pocket score multipliers.
  - Tight air landings (`<= 22 deg` clean, `22-38 deg` sketchy, `> 38 deg` or trough `s < 0.22` = wipeout).
  - Rail bogging on low-speed over-carves and pearling (`PEARLED_NOSEDIVE`) on un-angled steep drops.
  - `1x-8x` Critical Pocket Flow Multiplier with diminishing returns on repeated tricks.
- **Controls**: Left screen half = floating thumbstick that points the board (WASD fallback; fixed wave axes inside the tube so controls never flip). Right screen half = the rider's weight: vertical slide up = lean forward (speed), down = lean back (slow/stall) (R/F fallback, Space = stall); quick flicks launch airs and swipes in the air are tricks (J/L/I/K fallback).
- **Agent Workflow**: Product goals live in `docs/DESIGN.md`; the improvement loop (setup, picking backlog issues, tests via `tests/run_all.sh`, screenshots via `tools/capture/shots.gd`, PR rules) is in `docs/AGENT_PLAYBOOK.md`. Agents open PRs; only Matt merges.
