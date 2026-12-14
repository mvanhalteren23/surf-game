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
- **Controls**: Left screen half = floating thumbstick (WASD fallback); Right screen half = hold to stall (Space fallback) and directional swipes for tricks (J/L/I/K fallback).
