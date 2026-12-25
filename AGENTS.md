# Oasis

The active Map game lives under `godot/`. Start with `godot/map/README.md` for the rules and `docs/playtesting.md` for the native playtest and feedback workflow. The repository root also contains the older browser game.

Use the shared Map game screen, card inspector and drag handlers for playtesting. The desktop wrapper adds capture and feedback. Keep game rules in the shared game modules and private card visibility in the viewer. Preserve the web and standard Windows export presets when working on desktop playtesting.

## Local commands

Run these from the repository root in Windows PowerShell.

- For quick iteration use `.\Playtest-Oasis-Dev.cmd` to run the private desktop scene from source. Restart the dev game after edits. Leave a running match alone.
- During active playtest sessions, check `node tools/playtest-backlog.cjs` at the start and before handoff. Run `node tools/playtest-watch.cjs` during longer sessions and check its output between tasks. Stop it when the session ends. The watcher covers new Sends only. Inspect the report and frame before assigning work. Treat the suggested owner as a hint. Track progress by report ID as described in docs/playtesting.md. Never treat a receipt as proof of a fix.
- Launch the private build with `.\Playtest-Oasis.cmd`. Rebuild after source changes with `.\tools\build-playtest.ps1` using Godot 4.6.2 and matching Windows release templates.
- List feedback with `node tools/playtest-inbox.cjs` when reviewing playtest reports. Local screenshots and notes in `.playtest/` are private and ignored by Git.
- Test the feedback bridge with `node --test tools/playtest.test.cjs`. The tests use a stand-in for the live service.
- Run focused Godot tests such as `godot --headless --path godot --script res://tests/map_match_test.gd`. Use the engine path in the build script if Godot is absent from PATH. The desktop capture test needs a real renderer.

## Collaboration

For Oasis UI proposals, implementation and review, read and apply `skills/oasis-ui/SKILL.md`. Include that path in UI specialist assignments.

Explain engineering decisions in terms of what the player sees, what changes in game state, and how to verify it. For delegated work, keep one integration owner and give each specialist a distinct scope. Collect findings, check the combined result and flag any untested behavior.

### Coordination and review

- Use the primary Codex session as lead engineer and project coordinator. Explain major design and architecture decisions to the game designer before implementing them.
- Use specialist subagents for independent rendering, animation, gameplay, AI, balance, and testing work when appropriate. Run independent tasks in parallel. Give each agent explicit file or function ownership, acceptance checks, and shared interfaces.
- The coordinator owns integration, resolves overlap, checks the combined build and tests, and presents actual in-game screenshots for visual changes. Report what was tested and any limitations.
- Before drawing balance conclusions from AI play, verify Map search quality, hidden-information boundaries, and the exact rules version being tested.
- Do not merge branches or pull requests without explicit permission from the designer. This applies to the coordinator and all subagents.
