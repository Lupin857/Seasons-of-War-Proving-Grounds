# Native AI and differential tests

The standalone match runner executes the compiled policies, search, world sampling and rules. See ../README.md for the full-game test. The narrower tree fixture below isolates branch selection using recorded outcomes.

## Profiling the Hard seat

After the full match suite, run the following from the repository root in PowerShell. Set `$Zig` to the compiler used for the suite.

```powershell
$prof = node tools/profile-native-hard.cjs
if ($LASTEXITCODE) { throw 'Profiler source mismatch' }
& $Zig c++ -std=c++17 -O3 -DNDEBUG -I .playtest/native-map "$prof/ai/match.cpp" -o "$prof/profile.exe"
if ($LASTEXITCODE) { throw 'Profiler build failed' }
& "$prof/profile.exe" .playtest/native-map/match.trace 538733
if ($LASTEXITCODE) { throw 'Profile did not reproduce the reference' }
```

The profiler adds counters only to a disposable source copy. It reports exclusive wall time for seat 1, which plays Hard against Tree in this fixture. Counters include timer overhead. Use the normal executable for performance comparisons. The world category includes game copies made before entering a rollout. The probe category includes early returns, generating options and sampling keys. The search category includes host work outside the other timers. Only compare profiles that finish with a matching decision trace.

## Tree-only fixture

The enabled path in godot/map/ai_tree.gd owns this experiment. Its inherited
_finish_trial and best methods live in godot/map/ai_search.gd. This directory
is independent of the player, existing native combat module and balance runs.

Create a new Search per decision. Supply legal root actions in their original
order as engine-generated tie tokens. For each begin(), use the returned root
index and batch_id() to select the action and paired world. Call select() only
when can_extend() and the viewer has multiple options. Intern the entire
viewer observation and ordered menu by structural equality, scoped to one
decision. Pass an opaque ID and the engine hash offset. A -1 result delegates
the visit to Shop simulation. Call finish() exactly once per completed trial.
Discard the search on simulation failure. Take best() after done().

From the repository root, run the standalone comparison with a C++17 compiler
in the developer shell. As with other automated tests, leave active matches
alone and serialize Godot launches.

~~~powershell
.\tools\test-map.ps1 -Script (Resolve-Path native/ai/oracle.gd).Path
cl /std:c++17 /O2 /EHsc /Fo.playtest\ai-tree.obj /Fe.playtest\ai-tree.exe native\ai\replay.cpp
.\.playtest\ai-tree.exe .playtest\ai-tree.trace
~~~

The oracle uses map_ai_tree_guard_test.gd positions for both seats and hidden
twins across planning, Shop and score. The trace stays private. Expected
branch choices, counts and final indexes are assertions. Engine hashes,
observation IDs, option counts and outcomes are inputs. The comparison does
not measure rollout speed or decision quality. For this fixture Godot supplies rules, sampling, rollout policy
and observations. Equal UCB priority with a tie
hash collision may sort differently between runtimes. Before adoption, extend
coverage to that case, depth 12 and end-to-end game traces. The harness pairs
hidden twins at 1x and 3x on seat zero and 2x and 4x on seat one.
