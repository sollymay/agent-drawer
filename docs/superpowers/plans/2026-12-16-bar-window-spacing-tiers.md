# Bar Window, Spacing, Tier Colors Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let the user pick which limit window the bar shows, fix the icon→count spacing to the shell's own figure convention, and color limits green/yellow/red by 35%/85% thresholds from the theme.

**Architecture:** One new string setting (`barLimit`, `"auto"` or a window label) drives a "Bar shows" selector row in the limits view and the bar readout; the spacing is a token-computed row gap; tier colors come from `Color.warning`/`Color.urgent` plus the theme's own `green` parsed from the current theme's `colors.toml` the same way the shell's Color.qml does it. QML logic stays in pure functions covered by the node extraction harness.

**Tech Stack:** QML (QtQuick + Quickshell.Io FileView + qs.Commons/qs.Ui), Python+node test harness, Omarchy tooling for verification.

**Spec:** `docs/superpowers/specs/2026-12-16-bar-window-spacing-tiers-design.md`

## Global Constraints

- Work in `~/.config/omarchy/plugins/agent-drawer` on `master` (user's standing choice this session: live dir, direct commits; the prior feature branch was merged and deleted).
- Every new QML `Text` with record data sets `textFormat: Text.PlainText`; theme file content is untrusted — strict `#rrggbb` validation, `Color.accent` fallback.
- Setting writes only through `writeStringSetting` (single-flight writer). The `--json` CLI needs quoted strings: `omarchy bar set agent-drawer <key> '"value"' --json`.
- The shell's plugin hot-reload no-ops for this plugin: final verification runs after `omarchy restart shell`, with save/restore of any live settings touched.
- Tests: `python3 -m unittest discover -s tests` (includes the node harness when node exists). New QML logic is RED-first in `tests/panel_logic.test.mjs`.
- Manifest version 1.3.0 in Task 1; commit per task, `feat:`/`fix:` style.

## Review Focus

1. **Pinned label absent from the record** (agent switched, or a window renamed): the bar falls back to the fullest window, never blank or stale — pinned by a node test.
2. **Pinned window expired**: bar reads `0%`, not the last stored percent or `—` — pinned by a node test.
3. **Theme with no `green` key** (or unreadable colors.toml): tier color falls back to `Color.accent`, never an invalid color or a crash — pinned by a node test of the pure fallback chooser plus defensive parse.
4. **Boundary percents**: 34.9% green, 35% yellow, 85% yellow, 85.1% red — pinned by node tests of `limitTier`.
5. **Spacing on a theme with different bar tokens** (iconSlot == iconCanvas): the formula degrades to the plain `Style.space(6)` gap, never negative — pinned by inspection of the formula and a look-render check.

---

### Task 1: Bar shows a chosen limit window

**Files:**
- Modify: `manifest.json` (schema, defaults, version 1.3.0)
- Modify: `Panel.qml`
- Modify: `tests/panel_logic.test.mjs`, and its harness stubs
- Modify: `README.md` (Settings row, Features bullet)

**Interfaces:**
- Consumes: `statsView()`, `limitWindows(nowMs)`, `limitSummary(limits)`, `writeStringSetting`, `root.setting`, the Runs-row Button pattern.
- Produces:
  - `barLimitChoice() -> "auto" | <label>` — `String(root.setting("barLimit", "auto"))`.
  - `chooseBarLimit(value)` — no-op when equal, else `writeStringSetting("barLimit", value)`.
  - `windowButtonLabel(label) -> string` — parenthetical stripped, `"Limit"` when the result is empty (mirrors Omarchy's own `windowTitle`).
  - `barLimitOptions() -> [{value, label}]` — `Auto` plus one entry per `limitWindows(Date.now())` window, `value` = full label, `label` = `windowButtonLabel(label)`.
  - `displayBarWindow(windows) -> window | null` — the pinned window when its label is present, else the fullest (max `percent`), else null.
  - `barStatsText()` limits branch — over `limitWindows(Date.now())`: `displayBarWindow` → `Math.round(percent * 100) + "%"`, `—` when no windows, blank while loading.
  - `barLimitPercent() -> number` — the displayed window's percent in limits view (after `displayBarWindow`), `-1` otherwise; drives the count's tier color in Task 2.
  - `barCountTooltip()` limits view — `"Fullest limit window. Right click to flip to tokens."` (auto) / `"{Window} limit. Right click to flip to tokens."` (pinned, via `windowButtonLabel`).
  - QML: in `limitsSection`, a "Bar shows" row above the empty-state text — caption label left, right-aligned Row of `Button`s (Repeater over `barLimitOptions()`, Runs-row Button properties, `selected` on match, `onClicked: root.chooseBarLimit(modelData.value)`).

- [ ] **Step 1: RED tests in `tests/panel_logic.test.mjs`**

Add `barLimitChoice`, `chooseBarLimit`, `windowButtonLabel`, `barLimitOptions`, `displayBarWindow` to the extracted `NAMES`; extend the harness `makeApi` stub so `root.setting` serves `barLimit` from `opts.barLimit`. New checks (watch them fail against current code):
- Pin beats fullest: record where weekly is fullest (`0.26`) and rolling is `0.17`; `barLimit: "Rolling (5h)"` → `barStatsText() === "17%"` (current code answers `"26%"`).
- Pinned expired: rolling `0.49` with past `resetsAt`, pinned → `"0%"` (current answers the fullest other window).
- Pinned label absent: `barLimit: "Session"` with no such window → fullest `"26%"`.
- Auto unchanged: no `barLimit` → `"26%"`.
- `windowButtonLabel("Rolling (5h)") === "Rolling"`, `windowButtonLabel("") === "Limit"`.
- `displayBarWindow` returns the pinned object itself (label identity) when present.
- Tooltip: pinned → `"Rolling limit. Right click to flip to tokens."`; auto → `"Fullest limit window. Right click to flip to tokens."`.

- [ ] **Step 2: Run suite, watch the new checks fail**

Run: `python3 -m unittest discover -s tests -v`
Expected: `test_panel_logic` FAIL listing the pin/fallback/tooltip checks; collector tests unaffected.

- [ ] **Step 3: Implement in `Panel.qml` and `manifest.json`**

The Interfaces above, verbatim names. Manifest: `"version": "1.3.0"`, defaults gain `"barLimit": "auto"`, schema gains `{ "key": "barLimit", "type": "string", "label": "Bar shows", "defaultValue": "auto", "description": "Which limit window the bar count shows in the limits view: auto (the fullest), or one window's name." }`. Keep `limitSummary` (used by nothing after this task? — if unused, delete it and its test rather than leave dead code; the mjs pin checks replace it).

- [ ] **Step 4: Run suite, watch it pass**

Run: `python3 -m unittest discover -s tests -v` — Expected: PASS, all checks.

- [ ] **Step 5: Validate and render**

`omarchy plugin validate`; look render with `--set 'settings={"statsView":"limits","barLimit":"Rolling (5h)"}'` — OCR reads the rolling percent, not the weekly; no new QML problems beyond the two pre-existing QColor warnings.

- [ ] **Step 6: README**

Settings table row: `Bar shows | auto | Which limit window the bar count shows; also pickable in the limits view`. Features bullet: mention picking the bar's window.

- [ ] **Step 7: Commit**

`git add -A && git commit -m "feat: bar shows a chosen limit window"`

### Task 2: Tier colors from the theme

**Files:**
- Modify: `Panel.qml`
- Modify: `tests/panel_logic.test.mjs`

**Interfaces:**
- Consumes: `Color.warning`, `Color.urgent`, `Color.accent`, `Quickshell.Io` (FileView, already imported), `limitWindows`, Task 1's `barLimitPercent()`.
- Produces:
  - `limitTier(percent) -> "green"|"yellow"|"red"` — `p < 0.35` green, `p <= 0.85` yellow, else red; non-finite/negative reads green.
  - `themeGreenRaw` — string property, `"#rrggbb"` or `""`; a watched `FileView` on `$XDG_STATE_HOME/omarchy/current/theme/colors.toml` (`watchChanges: true`) re-parses on load and on file change; accepts `green` or `color2`, strictly `#` + 6 hex digits, else `""`.
  - `limitTierColor(percent) -> color` — green → `themeGreenRaw` when valid else `Color.accent`; yellow → `Color.warning`; red → `Color.urgent`.
  - `LimitRow`: fill and value-text color from `limitTierColor(window.percent)`; `font.bold` only when `limitTier(...) === "red"`; the `alarming` property is deleted.
  - `barTokens` color: `root.statsView() === "limits" && root.barLimitPercent() >= 0 ? root.limitTierColor(root.barLimitPercent()) : (button.active && button.useActiveColor ? button.activeColor : root.dim)`.

- [ ] **Step 1: RED tests**

Add `limitTier` to extracted `NAMES`. Checks: `0.349 → "green"`, `0.35 → "yellow"`, `0.85 → "yellow"`, `0.86 → "red"`, `-1 → "green"`, `NaN → "green"`. (Color plumbing and FileView are QML-side; the pure function is the logic under test.)

- [ ] **Step 2: Run suite, watch the new checks fail**

Expected: `test_panel_logic` FAIL on `limitTier` being undefined.

- [ ] **Step 3: Implement**

The functions and bindings above. The FileView lives inside the root Panel with a short comment tying it to Color.qml's own read of the same file.

- [ ] **Step 4: Run suite, watch it pass**

Expected: PASS.

- [ ] **Step 5: Validate + render sanity**

`omarchy plugin validate`; default look render — no new QML problems; journal of the render free of FileView errors.

- [ ] **Step 6: Commit**

`git add -A && git commit -m "feat: color limit windows green/yellow/red from the theme"`

### Task 3: Bar figure spacing + live verification

**Files:**
- Modify: `Panel.qml` (Row spacing)
- Read: look renders, journal

**Interfaces:**
- Consumes: `Style.space`, `Style.bar.iconSlot`, `Style.bar.iconCanvas`.
- Produces: the icon→count ink gap equals the shell's figure convention (`Style.space(6)` from the icon canvas edge), via Row `spacing: Style.space(6) - (Style.bar.iconSlot - Style.bar.iconCanvas) / 2` — never negative (`Math.max(0, ...)`).

- [ ] **Step 1: Baseline render**

`omarchy agent look plugin ... --out /tmp/opencode/spacing-before.png`; `tesseract … tsv` records the count text's left edge (2x render — note logical px = px/2).

- [ ] **Step 2: Change the Row spacing**

Replace `spacing: Style.space(5)` with the token formula, clamped at 0, with a comment naming the convention.

- [ ] **Step 3: After render + measure**

Render again; OCR TSV shows the count moved left by ~(dead-space) logical px (≈5 on this theme: (27−16)/2 − 5 + ... expected net ≈ −5px from the old position); no new QML problems. Render at `--set 'settings={"statsView":"limits"}'` too.

- [ ] **Step 4: Suite + validate**

`python3 -m unittest discover -s tests -v` and `omarchy plugin validate` — both green.

- [ ] **Step 5: Commit**

`git add -A && git commit -m "fix: space the bar count at the shell's figure gap"`

### Task 4: Deliver live

- [ ] **Step 1: Restart the shell**

`omarchy restart shell`; wait for the fresh PID; `omarchy-shell -q agent-drawer refresh` answers; journal free of agent-drawer errors.

- [ ] **Step 2: Confirm the user's settings are untouched**

shell.json agent-drawer entry: no `barLimit` key (absent = auto), `statsView` at its saved value.

- [ ] **Step 3: Hand the user the live checks**

Bar count now sits close to the logo; right-click the count flips views; the limits view's "Bar shows" row pins a window; rows and bar percent are tier-colored (all green at current 12–26% usage; yellow appears at 35%).
