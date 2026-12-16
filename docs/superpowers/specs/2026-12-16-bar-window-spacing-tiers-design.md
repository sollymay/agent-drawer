# Agent Drawer: bar window choice, spacing, tier colors

**Date:** 2026-12-16
**Status:** approved design (conversation), not yet built

## Intent

Three follow-ups to the limits view, from the user's own words: the bar shows
the weekly window because it shows the fullest one — make the displayed
window chooseable on the limits view; the count sits too far from the logo —
match the shell's own figure spacing; and limit colors should read as
traffic-light tiers from the theme.

## Goals

- **Bar window choice.** A "Bar shows" selector row in the limits view:
  `[Auto] [Rolling] [Weekly] [Monthly]` (record labels, parentheticals
  trimmed). `Auto` = the fullest window (today's behavior). A pinned window
  stays on the bar even when it is no longer the fullest; an expired pinned
  window reads `0%`. Stored as the `barLimit` setting (string, default
  `"auto"`), so bar and panel agree and it survives restarts and agent
  switches (labels are agent-agnostic keys). The count's tooltip names the
  choice.
- **Spacing.** The icon button reserves a 27px slot for a 16px icon canvas,
  so the visual icon-to-count gap is ~12px — twice Omarchy's own figure
  convention (6px from ink). Fix to that convention, computed from theme
  tokens (`Style.bar.iconSlot`/`iconCanvas`, `Style.space(6)`) so any theme
  lands right.
- **Tier colors.** Green below 35%, yellow 35–85% inclusive, red above 85%,
  on the limits rows (meter fill + percent) and the bar count while it shows
  a limit. Green: the theme's own `green` from
  `~/.local/state/omarchy/current/theme/colors.toml` (parsed exactly as the
  shell's Color.qml does; `color2` alias too), live on theme switches via a
  watched FileView, falling back to `Color.accent` when a theme has none —
  the shell exposes no green token of its own. Yellow: `Color.warning`
  (the theme's yellow). Red: `Color.urgent` (the theme's red). Red keeps the
  bold styling from the old ≥90% urgency.

## Non-goals

- No per-row "this one is on the bar" marker — the selector row shows it.
- No change to click targets, the drawer, the collector, or the tokens view.

## Approaches considered

1. **Chosen:** label-keyed `barLimit` string setting with an Auto default;
   button row in the limits view.
2. Per-row click-to-pin — rejected: undiscoverable, and a second click to
   unpin is invisible.
3. Manifest enum of window positions — rejected: labels vary by agent;
   positions shift when a provider adds a window.
4. Fixed green constant — rejected: violates "from the omarchy theme".

## Constraints

- The theme's colors.toml is untrusted input: strict `#rrggbb` validation
  before use; unreadable/missing file falls back to `Color.accent`.
- Manifest version bumps 1.2.0 → 1.3.0.
- The shell's plugin hot-reload is broken for this plugin (proven this
  session: reload IPC accepted, code unchanged) — the finished work must be
  verified after `omarchy restart shell`, not trusted to hot-reload.

## Left to the builder

- Exact "Bar shows" row layout (label left, buttons right, Runs-row style).
- How the bar count learns the displayed window's percent for coloring.
