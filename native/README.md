# Native Map migration

The standalone simulator and fresh matches in the verified Windows player
share native/map/session.hpp. Godot sends revision-checked actions through
the GDExtension and uses a local state mirror for presentation. The test
suite alone never installs a DLL. See docs/playtesting.md for delivery.

If a command commits but the new mirror cannot be read, NativeRules blocks
commands immediately. The screen cancels the rival, stops input and defers
exit until the callback returns. Only the closing owner releases the session.
The diagnostic export drops one snapshot after a real draft pick to verify
this path. Do not retry an action whose commit has already succeeded.

The source launcher, ordinary exports and lab presets retain reference rules.
For a fresh native game, Hard is the ActiveHard alias in native/ai/light.hpp.
Reference selects the historical Godot policy for differential tests, while
Promoted freezes the first 396–104 winner for comparisons. Neither selector
is exposed to the player. Old transcripts intentionally exercise old policies.
The production fixture in tools/native-strength/promotion.cpp also checks
the new trajectory against the archived winner. Generate its FROZEN control
using the second proof snapshot, including both generated catalog headers.
Never infer live strength from the timing of the historical replay.

The self-play recorder uses two default Hard seats with no policy overrides.
tools/native-strength/selfplay.cjs pins the binary, catalog, sources and
independent seed list before launch. Keep the data in the private run folder.
Run tools/native-strength/study.py on the validated matches.jsonl only.
Keep the GDScript reference intact during migration. A rule change must update
the reference and its parity cases before a migration result can count.

Run `./tools/test-native-map.ps1` from the repository root in PowerShell.
The script uses the project's headless Godot tester and the local Zig C++
compiler. Use -Zig for a different Zig path. Logs and generated deals stay
in .playtest. Run the test on a trusted checkout only.

## What the suite verifies

The ordered catalog headers come from the live data. Game owns legal transitions,
deal RNG, effects, battles, round recovery and scoring. Session owns private
formation commitments and seat configuration. AI constructs an observation for
the acting seat before sampling. Authoritative state and the trusted mirror
contain hidden cards and must never become search inputs or network messages.

- The regular suite includes scripted rules, sales, shop, contested movement,
  equipment, hidden worlds, policy and search fixtures with negative controls.
- Use -FullMatch to record the development game (538733, 10 VP, Tree vs Hard).
  match.cpp uses Session.step with capture disabled and plays independently
  before opening the expected trace. Each seat receives its observation.
  The optional report is confined to the local test process. Compare
  branch counters, selected actions, RNG and intermediate state with checkpoints.
  Run both Godot scripts with --dev-seed=N for another development fixture,
  then pass the seed after the trace paths to both binaries.
- With both 538733 and 531407 traces present, tools/bench-native-session.ps1
  runs the native executable in bounded separate processes. It verifies the
  chosen branches, work and terminal result before counting a completion.
  Each process plays one game. Report batch wall time per completion separately
  from the individual gameplay clock, which excludes deal and verification.
  Repeated seeds are timing samples only. They cannot measure playing strength.
- Use tools/test-native-bridge.ps1 -Session after recording the reference.
  The staged Windows Godot project loads a private DLL. The client checks the
  generated catalog identity. Commands operate on copies and commit only at
  the expected revision. Playback capture is optional and outside rollouts.
  Only the host can read the state packet. Keep it inside the local adapter.

## Release gates

Keep the current player on the reference until full command and frame checks,
hidden-information tests, real match playback and packaged builds pass. Never
fall back during a match. Verify the new path before removing duplicate rules.
The strength comparison and balance study remain separate and paused.
