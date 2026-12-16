# Agent Drawer: above fullscreen windows

**Date:** 2026-12-16
**Status:** approved design (conversation), not yet built

## Intent

Invoking the drawer must show it even when a window in true fullscreen covers
the monitor. Today Hyprland 0.57 renders a true-fullscreen window exclusively
— nothing composites above it — so the drawer opens invisibly behind it
(reproduced twice on this machine, including via the user's exact SUPER+F
path on their scrolling workspace). Omarchy's own Quake console has the same
compositor limitation.

## Established facts (live experiments on this machine)

- True fullscreen (`SUPER+F`, `mode: fullscreen`, fs=2) hides the drawer — any
  layout, active workspace or special workspace alike.
- Maximized (`SUPER+ALT+F` "full width", fs=1) and normal tiled columns on a
  scrolling workspace do NOT hide it.
- Demoting the covering window from fs=2 to fs=1 makes the same open drawer
  plainly visible (validated on the user's real scrolling workspace).

## Design

On `show`: find a window in true fullscreen (fs=2) on the focused monitor's
active workspace; demote it to maximized (visually near-identical; the bar
reappears) and remember its address in a runtime file. This runs before the
already-open early-return too, so invoking the drawer when a window was
fullscreened over it recovers the same way. On `hide`: give the state back —
only if the remembered window still reads fs=1 (the user re-fullscreening it
themselves, or closing it, is left alone), then forget. The same give-back
runs when the drawer's window is killed (restart, launcher change), so a
dying drawer never strands a borrowed state.

## Non-goals

- No layer-shell rewrite of the drawer (it is a real terminal window by
  design).
- No change for maximized/"full width" or normal tiled windows — already fine.

## Constraints

- All changes in `bin/agent-drawer` (bash). No bash test harness exists, so
  verification is the documented live reproduction: fs transitions 2→1 on
  show, 1→2 on hide, drawer visible in a screenshot over the demoted window,
  with verified-close test-window hygiene (unique per-run titles, close
  confirmed by address disappearance).
- Manifest version 1.3.0 → 1.4.0; the README's "Floats over everything … in
  front of fullscreen apps" bullet currently overclaims and is rewritten to
  describe the borrowed-state behavior.
- Panel.qml changes need `omarchy restart shell` to reach the live bar (the
  hot-reload no-op, established earlier this session); the bash script is
  read fresh by every invocation and needs no restart.
