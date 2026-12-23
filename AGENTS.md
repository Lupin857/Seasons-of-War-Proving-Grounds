# Oasis

The active Map game lives under `godot/`. Start with `godot/map/README.md` for the rules and `docs/playtesting.md` for the native playtest and feedback workflow. The repository root also contains the older browser game.

Use the shared Map game screen, card inspector and drag handlers for playtesting. The desktop wrapper adds capture and feedback. Keep game rules in the shared game modules and private card visibility in the viewer. Preserve the web and standard Windows export presets when working on desktop playtesting.

## Local commands

Run these from the repository root in Windows PowerShell.

- Launch the private build with `.\Playtest-Oasis.cmd`. Rebuild after source changes with `.\tools\build-playtest.ps1` using Godot 4.6.2 and matching Windows release templates.
- List feedback with `node tools/playtest-inbox.cjs` when reviewing playtest reports. Local screenshots and notes in `.playtest/` are private and ignored by Git.
- Test the feedback bridge with `node --test tools/playtest.test.cjs`. The tests use a stand-in for the live service.
- Run focused Godot tests such as `godot --headless --path godot --script res://tests/map_match_test.gd`. Use the engine path in the build script if Godot is absent from PATH. The desktop capture test needs a real renderer.

## Collaboration

Explain engineering decisions in terms of what the player sees, what changes in game state, and how to verify it. For delegated work, keep one integration owner and give each specialist a distinct scope. Collect findings, check the combined result and flag any untested behavior.
