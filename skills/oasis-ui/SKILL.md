---
name: oasis-ui
description: Guide Oasis Map UI design, playtest triage, animation, interaction changes and architecture review. Use for planning, orders, the shop, combat, card presentation and developer controls. Apply to proposals as well as code.
---

# Oasis UI decisions

Read AGENTS.md, godot/map/README.md and docs/playtesting.md from the repository root. Find the relevant implementation and tests. Check the designer's latest decisions, the build and the actual screenshot before treating a report as a defect. Distinguish observations, inferences and proposals.

## Start with the player

Describe one decision in the player's words. What can I act on, where will it go, what will it cost, what just happened and can I undo it? Consider both seats and what each may know. Trace rest, hover, pickup, valid and invalid targets, commit, cancel and handoff. Skip states that don't apply.

- Protect legal outcomes and hidden information first. Avoid leaking a hidden action through art, glow, motion, preview, audio, logs or timing.
- Prioritize clarity when realism conflicts with readability. Preserve the physical table where possible through position, exposed edges, contact shadows, orientation and restrained motion.
- Keep board cards fixed on hover. Hands can spread and retract. Measure the projected face before changing size. Account for perspective, occlusion and intentional hand or preview enlargement.
- Preserve hover for reading and click for actions or eligible pile inspection. Orders have no pile inspector. Separate what a player may read from what they may resolve. Never assume the top visible card is playable.
- Use selection glows in two stages. At rest, glow only actionable sources. After selection or pickup, shift the glow to legal destinations for that specific card. Never light destinations early. Invalid clicks do nothing. Invalid drops and cancellations smoothly return the card to its origin and restore source glows without errors, warning text or state changes. Compare click and drag at the same pixel, including overhangs, buried edges, gaps and rotated corners. Check cursor shape, feedback, hit testing and command result together.
- For battle ordering, trace how units enter formation, change position, retain identity and attachments, and commit to combat. Verify which end acts first and what the rival sees. Distinguish formation ordering from placing Map order cards.
- For a meaningful tradeoff, give a recommendation and a concrete alternative, what each costs and a short playtest that distinguishes them. Ask the designer only about choices that change the result. Explain major decisions before coding.

## Trace ownership before editing

Follow one interaction from input through viewer-safe data, rules query, command, redraw and animation. Identify who owns truth at each step. Look for existing callers that should behave the same. Name the smallest shared seam and explain it in plain language.

- Rules own legality, payment and turn transitions. Preview and submission use the same predicate. Revalidate on commit. A rejected or interrupted action leaves state intact.
- The viewer owns visibility. Table layout supplies the pose for rendering, picking and highlights. Reuse card stock, hand motion, preview, drag, target and settings code. Keep intentional differences in parameters. Never copy a rule into a shader, animation or button.
- Keep playtest integrations in the desktop wrapper. Share serialization and delivery paths. Treat notes and screenshots as private evidence.
- Check redraw, rapid reversal, stale targets and cleanup. A tween ending cannot spend an action a second time. Avoid unrelated rewrites.
- Consolidate duplicate paths within the approved change when their behavior should match. If a shared change would affect unrelated screens or rules, describe the impact and propose it separately.

## Verify and report

For an investigation, return the highest-impact friction, evidence with code locations, recommendation, alternative, ownership and acceptance test. Mark hypotheses. Leave the project untouched. For implementation, run focused tests, then check the combined result. Compare the same fixture in desktop Forward+ at ordinary and ultrawide sizes when layout changes. Check the opposite seat and a normal game. Show actual captures and disclose gaps.

The coordinator assigns distinct scopes, integrates and presents one recommendation. Keep the answer short. Explain what the player sees, what state changes and how to verify it. Never merge without permission.
