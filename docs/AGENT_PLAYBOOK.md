# Agent Playbook

How an agent (scheduled or on request) improves Dawn Patrol. The loop is:
**pick one backlog item → build it on a branch → prove it with tests and screenshots → open a PR → Matt plays it and merges.**
Merging to `main` runs the tests, then deploys the web build to https://dawn-patrol-web.vercel.app and builds the Android APK.

## 0. Setup (fresh session)
```bash
bash tools/agent_setup.sh          # Godot 4.7.2, Xvfb + Mesa for screenshots, imports the project
bash tests/run_all.sh              # must be green before you start
```

## 1. Pick work
- Open issues labelled `backlog`, highest priority first (`P1` before `P2` before `P3`). Within a priority, take the lowest issue number.
- Skip issues labelled `in-progress`, `needs-matt` or `blocked`, and any issue that already has an open PR.
- Comment on the issue that you're taking it and add the `in-progress` label.
- **One issue per PR.** If it's too big for one PR, do the first slice and write the rest up as new issues.

## 2. Build
- Branch: `agent/<issue-number>-<short-slug>` from the latest `main`.
- Follow `CLAUDE.md` exactly: Godot 4 GDScript only; no collision shapes on the wave; no `randf()` in physics (derive from `swell_seed` and time); greybox meshes until the art pass.
- Keep tunables as `@export` vars with a comment saying what the number means.
- Update `README.md` when controls or rules change, and `docs/DESIGN.md` "Current state" when a feature lands.

## 3. Prove it
- **Tests:** add or extend a test that fails without your change and passes with it (`tests/run_controls_tests.gd` is the usual home). `bash tests/run_all.sh` must be green.
- **Feel/tuning changes:** measure with a scripted rider (see `_stall_into_barrel`, `_setup_open_face` in the controls tests), and put the before/after numbers in the PR.
- **Anything visible:** render screenshots before *and* after:
  ```bash
  xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-driver vulkan --resolution 1280x720 \
    --script tools/capture/shots.gd -- build/shots/after EMERALD_POINT
  # The web build uses the Compatibility renderer, so check it too:
  xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-driver opengl3 --resolution 1280x720 \
    --script tools/capture/shots.gd -- build/shots/after_web EMERALD_POINT
  ```
  Look at every screenshot yourself before opening the PR. If something looks wrong, fix it or say so.
- **Self-review:** re-read the diff against `docs/DESIGN.md` pillars. Ask: does this make the game feel better to a player on a phone?

## 4. Open the PR
- Title: what a player will notice. Body (use the template): what changed, why, how it was verified (numbers), screenshots, and a **"Try this on your phone"** checklist of 2–4 concrete things to play.
- Upload screenshots by committing them to the `pr-shots` branch under `<issue-number>/` and linking the raw URLs, or attach them as a comment.
- Link the issue (`Closes #N`). Remove `in-progress`.
- **Never merge, never push to `main`, never deploy by hand.** Matt merges after playing it.

## 5. When stuck
- If the issue needs a decision (art direction, a design trade-off, anything costing money), add `needs-matt` with a short question and move on to the next issue.
- If the tests were already red before your change, fix that first in its own PR.

## Quality bars to keep checking
- Rider visible in every screenshot (camera never lost behind the wave).
- Board sits in the water; wake visible on both renderers.
- No control inversion when the camera changes.
- Determinism: same swell + same inputs → identical result (there are tests for this; keep them passing).

## Mechanics simulator

`godot --headless --script tools/mechanics_sim.gd -- 60` rides each break 60 times with a simulated
casual player (0.2 s reaction delay, noisy thumbs) and prints ride length, airs landed, tubes made and
what ended each ride. Run it before and after any change to riding, airs, tubes or obstacles.
Reference after the slow-motion pass: ~13 s rides, ~99% of simple airs landed, ~60% of tubes ridden out clean.
