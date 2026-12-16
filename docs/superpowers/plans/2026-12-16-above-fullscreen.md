# Above-Fullscreen Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Invoking the drawer shows it above a true-fullscreen window by borrowing that window's state for the drawer's duration.

**Architecture:** All bash, in `bin/agent-drawer`: `covering_fullscreen_window` finds an fs=2 window on the focused monitor's active workspace; `yield_covering_fullscreen` demotes it to maximized and remembers the address in a runtime file; the give-back (restore only when it still reads fs=1) runs at the end of `hide` and at the top of `kill_window`. Hyprland facts are established by live experiment and recorded in the spec.

**Tech Stack:** bash + hyprctl/jq (the script's existing toolkit); verification by live reproduction with screenshots and state queries.

**Spec:** `docs/superpowers/specs/2026-12-16-above-fullscreen-design.md`

## Global Constraints

- Work in `~/.config/omarchy/plugins/agent-drawer` on `master`, commit per task.
- Dispatch forms follow the script's existing `dsp`/`lua_str` conventions; fs=2 is "true fullscreen", fs=1 is maximized — never demote fs=1 windows.
- Test windows on the user's live session: unique per-run titles, moves verified in state queries, close confirmed by address disappearance plus a pkill backup.
- No bash harness exists: the failing test is the already-documented reproduction (fs=2 covering → drawer invisible); the passing test is the same reproduction with fs transitions 2→1→2 and a screenshot showing the drawer.
- `python3 -m unittest discover -s tests` and `omarchy plugin validate` stay green throughout (they cover the plugin's other parts; this change must not disturb them).
- Manifest version → 1.4.0; README's fullscreen bullet rewritten honestly.

## Review Focus

1. **Restore must not double-toggle a window the user re-fullscreened** — give-back checks fs==1 before unsetting; pinned by the live hide verification reading fs=2 through the whole give-back no-op.
2. **A drawer killed while a state is borrowed** (restart / launcher change) — `kill_window` gives the state back before killing; verified live by `agent-drawer restart` over a covering fullscreen window reading fs 2→1→2.
3. **Maximized windows must never be demoted or restored** — the finder matches fs==2 only, the restorer fs==1 only; verified by state queries across the live runs.
4. **The already-open path** — a window fullscreened over an open drawer, then the drawer invoked again, becomes visible; verified live.
5. **The give-back must not fire for windows on other workspaces or monitors** — the finder matches the focused monitor's active workspace id only.

---

### Task 1: yield and give back the fullscreen state

**Files:**
- Modify: `bin/agent-drawer`

**Interfaces:**
- Consumes: `focused_monitor_record`, `clients_json`, `dsp`, `lua_str`, `show_locked`, `hide_locked`, `kill_window`.
- Produces:
  - `covering_fullscreen_window` — prints the address of an fs=2 window on the focused monitor's active workspace, empty/none otherwise.
  - `demote_fullscreen <addr>` — unset `fullscreen`, set `maximized`.
  - `restore_fullscreen <addr>` — no-op unless the window still reads fs=1; unset `maximized`, set `fullscreen`.
  - `demoted_memory` / `remember_demoted <addr>` / `forget_demoted` — runtime file, like `target_marker`.
  - `yield_covering_fullscreen` — find + demote + remember; a no-op when nothing covers.
  - `give_back_fullscreen` — read + forget + `restore_fullscreen`.
  - Hooks: `show_locked` calls `yield_covering_fullscreen` before the already-open early return; `hide_locked` calls `give_back_fullscreen` after `restore_focus`; `kill_window` calls `give_back_fullscreen` before killing.

- [ ] **Step 1: Implement the helpers and hooks**

- [ ] **Step 2: Syntax check**

Run: `bash -n bin/agent-drawer` — Expected: silent.

- [ ] **Step 3: Non-destructive smoke over the current session**

`agent-drawer status` and a plain `agent-drawer toggle` cycle on the user's (non-fullscreen) workspace — Expected: shown then hidden, no state changes to other windows (query fs of all ws windows before/after: unchanged).

- [ ] **Step 4: Commit**

`git add bin/agent-drawer && git commit -m "feat: show the drawer above fullscreen windows"`

### Task 2: live verification

- [ ] **Step 1: The SUPER+F reproduction, post-fix**

Fresh test window (unique per-run title) on the active workspace → SUPER+F (fs=2 confirmed) → `agent-drawer show` → state: covering reads fs=1, drawer placed; screenshot: drawer visible over the demoted window.

- [ ] **Step 2: The give-back**

`agent-drawer hide` → covering reads fs=2 again; drawer parked.

- [ ] **Step 3: The already-open path**

Drawer shown (no covering window) → SUPER+F the test window over it → drawer invisible → `agent-drawer show` again (early-return path) → drawer visible, covering fs=1 → hide → fs=2.

- [ ] **Step 4: Re-fullscreened by the user**

Show over the covering window (fs 2→1) → re-SUPER+F the covering window itself (fs=2) → hide → give-back no-ops (fs stays 2, verified) → clean up.

- [ ] **Step 5: Cleanup hygiene**

Close confirmed by address disappearance; pkill backup; drawer left hidden; user's windows' fs/positions unchanged.

### Task 3: docs, version, delivery

**Files:**
- Modify: `README.md`, `manifest.json`

- [ ] **Step 1:** Version → 1.4.0; rewrite the "Floats over everything" bullet to describe borrowing the fullscreen state (bar reappears while the drawer is out; restored on hide).
- [ ] **Step 2:** Suites: `python3 -m unittest discover -s tests` + `omarchy plugin validate` — green.
- [ ] **Step 3:** `omarchy restart shell`; IPC answers; journal clean; hand the user the live checks (SUPER+F a window, invoke the drawer, both appear; hide restores).
