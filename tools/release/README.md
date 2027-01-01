# Oasis playtest builds

Use Actions  Oasis playtest  Run workflow to build without publishing.
Download both artifacts from the run and extract the inner release zip.
Publishing a GitHub Release or prerelease tagged `playtest-YYYY-MM-DD.N` triggers
the same checks at the tagged commit and attaches both zips and Oasis-SHA256.txt
when both jobs succeed. A tag push alone does nothing. Use a fresh tag for a
replacement. Assets are never overwritten. Remove any partially uploaded assets
before retrying the publication job. Use mutable releases for this workflow.
Release creation by another workflow using GITHUB_TOKEN does not trigger it.

* Windows x64 and Apple Silicon macOS arm64 use Godot 4.6.2 and Map Playtest.
  macOS uses ad hoc signing for private testing. Gatekeeper may block downloads.
  No Apple Developer ID, notarization or Intel build is configured.
* Reference means the tagged tree predates native Map. Native means the tagged
  tree contains native/map, its catalog tools, player patch and tests. Stage in
  isolation, check the ABI, run native session checks and fail on integration
  errors. Never label Reference builds as the current native Hard AI.
* Each runner imports, exports and launches its package headless for 12 frames.
  Check actual rendering, input and a match on each device before distribution.
  Feedback stays in the application's user-data directory under .playtest/reports.
  These downloads do not include the local Studio server or diagnostic player.
* Only the release upload job can write repository contents. PR and manual
  runs keep artifacts for seven days. The local Windows installation and the
  diagnostic delivery checks in tools/build-playtest.ps1 remain separate.
