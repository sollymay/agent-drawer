# Agent Drawer: limit windows and a Usage / Limits selector

**Date:** 2026-12-15
**Status:** approved design, not yet built

## Intent

Show OpenCode's 5-hour / weekly / monthly limit windows in the Agent Drawer
plugin, switchable with the token stats it shows today. The limits already
exist in Omarchy's shared usage record
(`~/.local/state/omarchy/agents/usage/<agent>.json`, e.g. `Rolling (5h) 49%`,
`Weekly (7-day) 19%`, `Monthly 9%`), but the plugin's OpenCode collector reads
only `opencode.db` and drops them, so they never reach the bar or the panel.

## Goals

- **One persisted setting** (`statsView`: `tokens` | `limits`, default
  `tokens`) drives everything, so the bar and the panel can never disagree.
- **Panel selector** — a two-button row in the style of the existing "Runs"
  row, under the hero — flips the stats area:
  - *Usage* view: today's tile, this-week tile, tokens by day, tokens by model
    (exactly today's content).
  - *Limits* view: one row per window (label, meter like the day chart's
    track, percent, time-until-reset), urgent color at ≥ 90%, expired
    windows shown at 0% with no countdown, tooltip with the exact percent
    and reset time.
- **Bar readout follows the setting**: today's tokens, or the fullest limit
  percent (e.g. `49%`).
- **Right-click the count text** flips `tokens ↔ limits` without opening the
  panel; right-click the icon still toggles the drawer, unchanged. Tooltips
  say what each does.

## Non-goals

- No fetching of limits ourselves — read what Omarchy already collected; no
  network calls.
- No change to the drawer window, shortcut, or restart behavior.
- No i18n catalogs; the plugin's strings are English today and stay that way.

## Approaches considered

1. **Chosen:** one persisted setting, with the panel selector, bar readout,
   and right-click cycle all reading and writing it.
2. Stacked sections without a selector — rejected: the panel is already long,
   and a selector was asked for.
3. An independent bar setting separate from the panel view — rejected:
   "both" means one choice everywhere; two settings can disagree.

## Constraints

- Settings persist through the existing system: `omarchy bar set
  agent-drawer <key> <value>`, so the manifest schema gains a `statsView`
  enum and the manifest version bumps to 1.2.0.
- The panel's settings writer is single-process (`settingsWriter`); writes
  must continue to go through `writeSetting`.
- Limit percent is a 0..1 fraction of a window spent, not a token allowance;
  there is no used/limit token ratio to print.

## My calls (not discussed, reject freely)

- No limits recorded and `limits` selected: the bar shows `—` (like the
  no-data token case) rather than silently falling back to tokens; the panel
  shows an empty-state line pointing at Omarchy's agents panel as the
  source of limits.
- Countdowns tick while the panel is open (a 60s timer gated on the panel
  being open and the limits view being shown); the bar readout refreshes
  only on the usage refresh interval, as it does today.
- The collector carries `limitsStale` / `limitsFetchedAt` through from the
  shared record, and the limits view mentions staleness in a tooltip.
- README and the README usage table updated: right-click the icon toggles the
  drawer; right-click the count flips the readout; how limits are read.

## Left to the builder

- Exact meter geometry, spacing, and tooltip wording in the limits rows,
  following the day chart's existing shapes.
- The merge point for OpenCode limits in `bin/agent-drawer-usage` (the
  collector already extracts limits for the shared-record path; reuse that
  extraction for the OpenCode path).
- Verification: `omarchy plugin validate`, `omarchy agent look plugin` with
  `--set statsView=limits` and default, screenshots of both views and the
  bar, and a run of the collector checking `limits` in its JSON output.
