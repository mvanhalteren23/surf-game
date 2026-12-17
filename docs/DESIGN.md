# Dawn Patrol — Design Doc

The north star for every change. Agents: read this before picking up work, and push back in the PR if a backlog item fights it.

## Vision
A mobile-first surf game that feels like *surfing*, not like a menu of tricks. Short sessions (one 90-second heat), a daily wave everyone shares, and a skill ceiling that keeps good players improving for months.

**The feeling we are chasing:** dropping into a glassy face at first light, drawing a clean line, setting a rail, pulling into the tube and getting spat out.

## Pillars (in priority order)
1. **Feel first.** Two-thumb control must be readable within 30 seconds and still rewarding after 30 hours. The left thumb points the board; the right thumb is your weight. Inputs never feel laggy, floaty or inverted.
2. **Read the wave.** The wave is the level. Players win by reading the pocket, the shoulder and the section, not by memorising button combos.
3. **Earned style.** Score rewards commitment (deep pocket, late stalls, long tubes, clean landings) and punishes spam. Repeated tricks pay off less each time.
4. **Fair and shared.** Physics is deterministic from the swell seed, so ghosts, the daily wave and leaderboards are honest.
5. **Quick to play, slow to master.** Under 10 seconds from launch to paddling. Every heat ends with a clear "here's what to try next".

## Current state (Dec 2026)
- 3 breaks (Dawn Reef, Emerald Point, Sunset Slab). Analytic wave (`WaveSurface.sample`), with paddle-in, drop-in, carve, barrel, air and wipeout.
- Two-thumb controls. Carving with a real board heading; scored cutbacks, snaps and bottom turns.
- Tube: locked behind-the-rider camera and a balance needle that gets harder the longer you stay.
- The falling lip lands in front of the rider's line (not on top of them), so the tube cam sees the rider in the barrel at every break; a test checks this.
- Tricks with a 1x–8x flow multiplier. Ghosts, Daily Wave (server seed), crews, leaderboard (Supabase).
- Missions, XP, levels, personal bests; start menu, pause, results.
- Inside flats between the wave and the beach (rideable, speed bleeds off, clean finish); whitewash behind the curl that catches riders who fall behind.
- Paddle-in with PADDLE + STAND UP buttons; STAND UP flashes in the optimal pop-up window.
- Art: greybox (primitive meshes, a Mixamo rig painted as a blond surfer dude, a stylised water shader). No audio pass yet.

## What "polished v1.0" means
A build we would be happy to put on the Play Store internal track and hand to strangers.

| Area | v1.0 bar (measurable where possible) |
|---|---|
| Onboarding | First-time players stand up within 3 tries; a guided first wave teaches paddle → pop-up → carve → stall. |
| Controls | No input-to-motion lag over 1 frame at 60 fps; no control flips on camera changes; tested on a Pixel. |
| Camera | Rider always visible: no frame where the rider is occluded for more than 0.3 s, at every break. |
| Feel / juice | Board sits in the water; wake, spray, rail lines; screen shake and slow-mo on big moments; haptics on Android. |
| Audio | Ocean ambience per break, board/rail sounds tied to speed and carve, lip throw, tube roar, UI sounds, one music bed. |
| Scoring clarity | Every scored move shows its name and points; the results screen explains the top three ways to score more. |
| Progression | 20 levels, unlockable boards with real handling differences, cosmetic wetsuits/boards; daily missions refresh. |
| Content | 3 polished breaks at minimum, each with a distinct wave personality and time-of-day look. |
| Performance | 60 fps on a Pixel 10 Pro; web build loads in under 10 s on broadband; no frame over 25 ms in the stress audit. |
| Stability | All test suites green; zero script errors in a 30-minute soak; save data never lost. |
| Online | Daily Wave and leaderboards work offline-first and recover cleanly when the network returns. |

## Out of scope for v1.0
Multiplayer in the same wave, a level editor, iOS, monetisation, real-world surf forecast data.

## Engineering rules
See `CLAUDE.md` (Godot 4 only, analytic wave with no collision shapes, determinism from `swell_seed`, greybox until the art pass).

## How work happens
See `docs/AGENT_PLAYBOOK.md`. The backlog is GitHub issues labelled `backlog`, ranked by `P1` / `P2` / `P3`. The top open `P1` gets picked up first.
