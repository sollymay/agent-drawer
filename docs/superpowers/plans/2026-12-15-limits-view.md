# Agent Drawer Limits View Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Show the agent's 5-hour / weekly / monthly limit windows in the Agent Drawer plugin, switchable with the token stats via one persisted `statsView` setting that the panel selector, the bar readout, and a right-click on the count text all share.

**Architecture:** The collector (`bin/agent-drawer-usage`) merges limit windows from Omarchy's shared usage record into the record it already prints for OpenCode. `Panel.qml` gains a Usage/Limits selector that flips its stats area, a `LimitRow` renderer matching Omarchy's agents panel (meter, percent, time-until-reset, urgent ≥ 90%), and a bar readout that follows the same setting; right-clicking the count text flips it. One setting, written through the panel's existing single-flight settings writer, keeps bar and panel in agreement.

**Tech Stack:** Python 3 (stdlib: sqlite3, json, unittest) for the collector and its tests; QML (QtQuick + qs.Commons/qs.Ui) for the plugin; Omarchy tooling for verification (`omarchy plugin validate`, `omarchy agent look plugin`, `omarchy bar set`).

**Spec:** `docs/superpowers/specs/2026-12-15-limits-view-design.md` (this plan argues from it; executors read both)

## Global Constraints

- Work in `~/.config/omarchy/plugins/agent-drawer` (its own git repo, clean tree). Never modify anything under `/usr/share/omarchy/`.
- Every new QML `Text` that can show record data sets `textFormat: Text.PlainText`. `PanelToolTip` and `BarIconButton`'s label are PlainText by construction; do not route dynamic text through any AutoText sink.
- New animation durations use `Style.duration(...)` with `Easing.OutCubic`; exits shorter than entrances; none over 300ms. (Existing bare `160` durations stay as they are.)
- All setting writes go through the existing `writeSetting`/`writeStringSetting` (the `settingsWriter` process is single-flight). Enum values are strings: use `writeStringSetting`, exactly as `chooseLauncher` does.
- Strings stay English; no i18n catalogs (plugin precedent).
- Verification renders use `omarchy bar set agent-drawer statsView <value> --json` to flip the live setting; capture the prior value from `~/.config/omarchy/shell.json` first and restore it after every render check. The key is absent today, meaning `tokens`.
- Test runs must isolate `XDG_CONFIG_HOME`, `XDG_DATA_HOME`, `XDG_STATE_HOME`, `XDG_CACHE_HOME` into temp dirs so the real usage record and cache are never touched by tests.
- Commit after every task, message style matching the repo (`feat: ...`).

## Review Focus

Failure modes the spec implies but the happy-path tests don't exercise; each pinned in the owning task's steps.

1. **Expired reset time** (`resetsAt` in the past): expect 0% and no countdown, never a negative or absurd duration. Omarchy's own writer zeroes expired windows before storing them, so live data rarely carries one — pin by code inspection of `limitWindows()`/`limitResetText()` in Task 3's review step, which must show `percent 0, resetMs 0` for expired entries.
2. **Shared record missing or unreadable**: expect a silent collector, limits staying empty, and the panel's limits empty-state text — not zeros or a crash. Pinned by Task 1 unit tests.
3. **Markup-shaped label** (e.g. `<img src=...>` in a limit label from a record): must render as literal text in the row label, the tooltip, and the bar readout. Pinned by Task 1 passing such a label through verbatim, plus Task 3/4 review steps confirming `textFormat: Text.PlainText` on every new `Text`.
4. **Stale limits** (`limitsStale: true`): numbers still shown, tooltip carries a last-updated note. Pinned by Task 1 unit test (carried through) and Task 3's `limitTooltip()` review step.
5. **Flip disagrees with panel**: right-click on the bar flips `statsView`; the panel opened afterwards must show the matching view. Pinned by Task 4's render checks across both values of the setting.

---

### Task 1: Collector merges limit windows into the OpenCode record

**Files:**
- Modify: `bin/agent-drawer-usage` (extract limits logic, add merge)
- Create: `tests/test_usage_collector.py`
- Modify: `README.md` ("How usage is read" gains the limits paragraph)

**Interfaces:**
- Consumes: existing `empty_record`, `collect_opencode`, `collect_from_omarchy_record`, `usage_record_name`, `default_agent`.
- Produces (later tasks rely on these record fields):
  - Record gains `limitsStale` (bool, default `False`) and `limitsFetchedAt` (int ms, default `0`) — for both collector paths.
  - `limits_from_source(source: dict) -> list` — each entry `{"label": str, "percent": float, "resetsAt": str}`; skips non-dict entries. Extracted from the code now inline in `collect_from_omarchy_record`, which switches to calling it.
  - `merge_shared_limits(record: dict, agent: str) -> None` — reads `$XDG_STATE_HOME/omarchy/agents/usage/<usage_record_name(agent)>.json`; returns silently on missing file or bad JSON; when read, always sets `record["limits"]`, `record["limitsStale"]`, `record["limitsFetchedAt"]`; sets `record["tierLabel"]` and `record["statusText"]` only when truthy in the source and empty in the record.
  - `main()` calls `merge_shared_limits(record, agent)` after the OpenCode branch (the shared-record path already carries limits).

- [ ] **Step 1: Write the failing tests in `tests/test_usage_collector.py`**

Stdlib `unittest` only. Load the collector (a file with no `.py` extension) via `importlib.machinery.SourceFileLoader`; run it end-to-end with `subprocess.run([sys.executable, str(MOD_PATH)], env=isolated_env)` where `isolated_env` points all four `XDG_*` vars at per-test temp dirs. Tests:

- `test_opencode_record_merges_shared_limits` — fake `$XDG_CONFIG_HOME/omarchy/defaults/agent` containing `opencode`; a fake `$XDG_DATA_HOME/opencode/opencode.db` with a `session_message` table (`id, session_id, type, data, time_created`) and one assistant row whose `data` JSON is `{"model": {"providerID": "opencode", "id": "test-model"}, "tokens": {"input": 100, "output": 20, "reasoning": 0, "cache": {"read": 30, "write": 0}}, "cost": 0.01}` and `time_created` is now in ms; a fake `$XDG_STATE_HOME/omarchy/agents/usage/opencode.json` with `"tierLabel": "Go"`, `"limitsFetchedAt": 1797000000000`, `"limitsStale": false`, and limits `[{"label": "Rolling (5h)", "percent": 0.49, "resetsAt": "2099-01-01T00:00:00.000Z"}, {"label": "Weekly (7-day)", "percent": 0.19, "resetsAt": "2099-01-02T00:00:00.000Z"}, {"label": "Monthly", "percent": 0.09, "resetsAt": "2099-01-03T00:00:00.000Z"}]`. Assert stdout JSON: `today.tokens == 150`, `available is True`, the three limits verbatim (labels, percents, resetsAt), `tierLabel == "Go"`, `limitsFetchedAt == 1797000000000`, `limitsStale is False`.
- `test_merge_shared_limits_missing_file` — call `mod.merge_shared_limits(record, "opencode")` with an empty state dir; record unchanged, no exception.
- `test_merge_shared_limits_unreadable` — shared record file containing `not json`; record unchanged, no exception.
- `test_merge_shared_limits_minimal_source` — shared record with only a `limits` list; `record["limits"]` set, `tierLabel`/`statusText` untouched.
- `test_markup_label_passes_through_verbatim` — a limit label of `"<img src=x>Weekly"` comes back exactly as written (rendering safety is pinned in Task 3/4).
- `test_shared_record_path_carries_staleness` — fake config with agent `claude`; `$XDG_STATE_HOME/.../claude.json` with `"limits": [{"label": "Weekly", "percent": 0.5, "resetsAt": "2099-01-01T00:00:00.000Z"}]`, `"limitsStale": true`, `"limitsFetchedAt": 1797000000000`; subprocess run; assert `limitsStale is True` and `limitsFetchedAt` carried, `statusText` from `usageStatusText` when present.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `python3 -m unittest discover -s tests -v` (from the plugin dir)
Expected: FAIL — `merge_shared_limits` does not exist (AttributeError), and the opencode record has empty `limits`/`tierLabel`.

- [ ] **Step 3: Implement in `bin/agent-drawer-usage`**

Extract the inline limits extraction in `collect_from_omarchy_record` into `limits_from_source(source)`; add the two fields to `empty_record`; have `collect_from_omarchy_record` set `limitsStale`/`limitsFetchedAt` from the source; add `merge_shared_limits(record, agent)` (reusing `usage_record_name`); call it from `main()` in the opencode branch. Keep the module importable (top-level code stays under `if __name__ == "__main__"`).

- [ ] **Step 4: Run the tests to verify they pass**

Run: `python3 -m unittest discover -s tests -v`
Expected: PASS, all 6 tests.

- [ ] **Step 5: Run the collector live and confirm**

Run: `bin/agent-drawer-usage | python3 -c "import json,sys; r=json.load(sys.stdin); print(r['tierLabel'], r['limitsStale'], r['limits'])"`
Expected: `Go False` and the three real windows (Rolling 5h / Weekly 7-day / Monthly with today's percents).

- [ ] **Step 6: Update `README.md` "How usage is read"**

Add a short paragraph: for OpenCode the limits come from Omarchy's shared usage record (`~/.local/state/omarchy/agents/usage/<agent>.json`) — the same windows the agents panel shows — merged onto the database's token counts; other agents already read that record wholesale.

- [ ] **Step 7: Commit**

```bash
git add bin/agent-drawer-usage tests/test_usage_collector.py README.md
git commit -m "feat: merge Omarchy's limit windows into the usage record"
```

### Task 2: Manifest gains the statsView setting

**Files:**
- Modify: `manifest.json`

**Interfaces:**
- Consumes: Task 1's record fields (nothing in the manifest does).
- Produces: setting key `statsView` (`tokens` | `limits`, default `tokens`) readable by `root.setting("statsView", "tokens")` in Task 3/4 and settable via `omarchy bar set agent-drawer statsView <value> --json`; manifest version `1.2.0`.

- [ ] **Step 1: Add the schema entry and default**

In `manifest.json`: bump `"version"` to `"1.2.0"`; add `"statsView": "tokens"` to `barWidget.defaults`; add to `barWidget.schema`:

```json
{ "key": "statsView", "type": "enum", "label": "Stats view", "options": [{ "value": "tokens", "label": "Usage" }, { "value": "limits", "label": "Limits" }], "defaultValue": "tokens", "description": "What the panel's stats area and the bar readout show: token counts, or how full the 5-hour, weekly and monthly limit windows are." }
```

Do not touch `barWidget.description` yet (the click-target copy changes with the behavior in Task 4).

- [ ] **Step 2: Validate and round-trip the setting**

Run: `omarchy plugin validate ~/.config/omarchy/plugins/agent-drawer`
Expected: passes.

Run: `omarchy bar set agent-drawer statsView limits --json`, then check `~/.config/omarchy/shell.json` shows `"statsView": "limits"` on the agent-drawer widget, then `omarchy bar set agent-drawer statsView tokens --json` and confirm the key reads `tokens`.
Expected: both writes succeed (proves the schema entry is live).

- [ ] **Step 3: Commit**

```bash
git add manifest.json
git commit -m "feat: add the statsView setting to the manifest"
```

### Task 3: Panel Usage/Limits selector and limits view

**Files:**
- Modify: `Panel.qml`
- Modify: `README.md` (Features bullet)

**Interfaces:**
- Consumes: Task 1's record fields (`limits`, `limitsStale`, `limitsFetchedAt`, `tierLabel`); Task 2's `statsView` setting; existing `root.setting`, `writeStringSetting`, `Style`, `PanelSectionHeader`, `PanelSeparator`, `PanelToolTip`, `Button`, `root.track`, `root.urgent`.
- Produces (Task 4 relies on all of these names):
  - `statsView() -> "tokens"|"limits"` — `String(root.setting("statsView", "tokens")) === "limits" ? "limits" : "tokens"`.
  - `chooseStatsView(value: string)` — no-op when equal, else `writeStringSetting("statsView", value)`.
  - `readonly property var statsViewOptions` — `[{value: "tokens", label: "Usage", tooltip: "Today's and this week's tokens, by day and model."}, {value: "limits", label: "Limits", tooltip: "How full the 5-hour, weekly and monthly limit windows are."}]`.
  - `limitWindows() -> [{label: string, percent: number(0..1), resetMs: number}]` — reads `usage.record.limits`; entries with non-finite or negative percent are skipped; a `resetsAt` in the past or unparseable yields `percent: 0, resetMs: 0`; otherwise `resetMs` is the absolute epoch ms.
  - `limitResetText(resetMs: number) -> "" | "Nm" | "Nh Nm" | "Nd Nh"` — relative to `root.nowMs`, minimum one minute, empty when `resetMs` not in the future.
  - `limitResetClock(resetMs: number) -> "16 Dec 04:20"` — local time, for tooltips.
  - `limitTooltip(window) -> string` — `"{pct}% used · resets {clock}"`, plus a `"Limits last updated {ago}"` line when `usage.record.limitsStale === true`.
  - `limitsEmptyText() -> string` — `"Reading usage…"` while loading, else `"{agentName} has no limit windows recorded. Omarchy's agents panel fetches them when it runs."`.
  - `limitTierText() -> string` — `tierLabel + " plan"` when non-empty, else `""`.
  - `property real nowMs` + a 60s repeating `Timer` gated on `root.opened && limitsSection.visible`; `nowMs` also refreshed in `onOpenedChanged`.
  - `component LimitRow` — `property var window` (one `limitWindows()` entry); label left, meter track between label and value (same shapes as `DayRow`: track `root.track`, fill width `parent.width * clamp(percent)`, fill color `root.urgent` when `percent >= 0.9` else foreground, `Behavior on width` with `Style.duration(160)`/`Easing.OutCubic`), value right-aligned in a fixed column sized by a `TextMetrics` of `"100% · 31d 1h"` showing `"{pct}% · {resetText}"` (percent urgent-colored at ≥ 0.9, otherwise dim), hover `MouseArea` + `PanelToolTip` with `limitTooltip(window)`.

- [ ] **Step 1: Implement in `Panel.qml`**

Add the helpers and `LimitRow` above the bar-contents section, mirroring the file's existing function style. Under the hero, add a centered `Row` of two `Button`s (Repeater over `statsViewOptions`, `selected` on match, `onClicked: root.chooseStatsView(modelData.value)` — copy the Runs row's Button properties: `hasCursor`, `bordered`, `foreground`, `fontFamily`, `fontSize: Style.font.caption`). Gate the stats area on `root.statsView() === "tokens"`: the TODAY/THIS WEEK `Row`, the empty-state `Text` (add the term to its existing `visible`), the day chart `Column`, and `modelSection`. Insert a `PanelSeparator` (visible with the section) plus a `limitsSection` `Column` (visible when limits view) holding: a header row (`PanelSectionHeader` "LIMITS" left, tier caption right, `visible: text !== ""`), the empty-state `Text` (visible when `limitWindows().length === 0`), and a `Repeater` over `root.limitWindows()` of `LimitRow`s. Every new `Text` sets `textFormat: Text.PlainText`.

- [ ] **Step 2: Validate**

Run: `omarchy plugin validate ~/.config/omarchy/plugins/agent-drawer`
Expected: passes.

- [ ] **Step 3: Render the limits view and inspect**

Save the current statsView (absent means `tokens`), then: `omarchy bar set agent-drawer statsView limits --json && omarchy agent look plugin ~/.config/omarchy/plugins/agent-drawer --out /tmp/opencode/limits-view.png`
Open `/tmp/opencode/limits-view.png`; also read the QML errors the command prints.
Expected: panel shows the selector (Limits selected), three rows — `Rolling (5h)`, `Weekly (7-day)`, `Monthly` — each with a meter, a percent + countdown, no QML errors. Restore statsView afterwards.
Review in code: `limitWindows()` zeroes expired windows (Review Focus 1); all new `Text`s are `Text.PlainText` (Review Focus 3); `limitTooltip` carries the stale line (Review Focus 4).

- [ ] **Step 4: Render the usage view and confirm no regression**

`omarchy agent look plugin ~/.config/omarchy/plugins/agent-drawer --out /tmp/opencode/usage-view.png` (statsView at its saved value)
Expected: the panel renders exactly as before the change (tiles, day chart, model chart), selector shows Usage selected, no QML errors.

- [ ] **Step 5: Fix anything the renders surfaced, re-render both views**

- [ ] **Step 6: Add the Features bullet to `README.md`**

Under Features: "**Limit windows.** How full the 5-hour, weekly and monthly windows are, with reset times — flip the panel between Usage and Limits, or right-click the bar count."

- [ ] **Step 7: Commit**

```bash
git add Panel.qml README.md
git commit -m "feat: add a Usage/Limits selector and limits view to the panel"
```

### Task 4: Bar readout follows the view; right-click the count flips it

**Files:**
- Modify: `Panel.qml` (bar row, `barTokenText`, count-text MouseArea, icon tooltip)
- Modify: `manifest.json` (`barWidget.description`)
- Modify: `README.md` (Usage table, Settings table)

**Interfaces:**
- Consumes: Task 3's `statsView()`, `limitWindows()`'s record, existing `limitSummary(limits)`, `handlePress(buttonCode)`; Task 2's setting.
- Produces:
  - `barStatsText() -> string` — replaces `barTokenText()`; tokens view: today's count exactly as today (blank while loading, `"—"` when no today record — **without** the old `"· {pct}%"` append, the limits are one right-click away now); limits view: `limitSummary(usage.record.limits)` when non-empty, blank while loading, `"—"` otherwise.
  - `flipStatsView()` — `writeStringSetting("statsView", statsView() === "tokens" ? "limits" : "tokens")`.
  - Count-text `MouseArea`: `onPressed` right button → `flipStatsView()`, anything else → `handlePress(mouse.button)`; gains `hoverEnabled: true` with `onEntered`/`onExited` calling `root.bar.showTooltip(this, ...)`/`root.bar.hideTooltip(this)` (the WidgetButton pattern), text: `"Tokens used today. Right click to flip to limit windows."` in tokens view, `"Fullest limit window. Right click to flip to tokens."` in limits view.
  - `BarIconButton` gains `tooltipText: "Left click opens the panel. Right click slides the drawer in or out. Middle click restarts it."`
  - `manifest.json` `barWidget.description`: "Left click opens the settings and usage panel. Right click the icon to slide the drawer in or out; right click the usage count to flip it between tokens and limits. Middle click restarts the drawer."

- [ ] **Step 1: Implement in `Panel.qml` and the manifest copy**

Rename `barTokenText` to `barStatsText` with the view-dependent body above (bind the count `Text.text` to it). Change the count-text MouseArea and add the icon tooltip. Update `manifest.json`'s `barWidget.description`.

- [ ] **Step 2: Validate and render both bar states**

`omarchy plugin validate ~/.config/omarchy/plugins/agent-drawer`; then with statsView saved/restored around each: `omarchy agent look plugin ~/.config/omarchy/plugins/agent-drawer --out /tmp/opencode/bar-tokens.png`, flip via `omarchy bar set agent-drawer statsView limits --json`, render `--out /tmp/opencode/bar-limits.png`, restore.
Expected: tokens render shows the count beside the icon (unchanged look); limits render shows e.g. `49%`; no QML errors in either.

- [ ] **Step 3: Check the flip round-trip**

Run: `omarchy bar set agent-drawer statsView limits --json`, then open the panel render from Task 3's flow (look with limits set) and confirm the panel selector shows Limits selected; then run `omarchy bar set agent-drawer statsView tokens --json` and render again — Usage selected, bar back to tokens.
Expected: bar and panel always agree (Review Focus 5). Restore the saved value. Note for the human partner: the live bar's right-click-on-count flip is the one thing the look tool cannot exercise — try it once on the real bar.

- [ ] **Step 4: Update `README.md`**

Usage table: split the right-click row — "Right click the bar icon | Slide the drawer in or out" and "Right click the count beside it | Flip the readout between tokens and limits". Settings table: add "Stats view | `Usage` | `Usage` or `Limits`; also flipped by right-clicking the bar count".

- [ ] **Step 5: Commit**

```bash
git add Panel.qml manifest.json README.md
git commit -m "feat: bar readout follows the view; right click flips it"
```

### Task 5: Final verification sweep

**Files:**
- Possibly Modify: whatever the sweep finds
- Read: all changed files, both rendered PNGs

**Interfaces:**
- Consumes: everything above; the spec's acceptance shape.

- [ ] **Step 1: Run the full local suite**

`python3 -m unittest discover -s tests -v` and `omarchy plugin validate ~/.config/omarchy/plugins/agent-drawer`
Expected: all pass.

- [ ] **Step 2: Confirm the live record and no shell errors**

`bin/agent-drawer-usage | python3 -c "import json,sys; r=json.load(sys.stdin); print(r['limits'])"` — three windows. Then `journalctl --user --since '15 min ago' | grep -i agent-drawer` — no new QML warnings or errors from the renders.

- [ ] **Step 3: Re-read the diff end to end against the spec**

`git diff main` — check: selector flips stats area only (drawer/size/shortcut sections untouched in both views); no `Text.PlainText` omission on any new `Text`; setting writes only via `writeStringSetting`; no edits outside the plugin dir; manifest version 1.2.0.

- [ ] **Step 4: Confirm the user's saved settings are restored**

`~/.config/omarchy/shell.json` agent-drawer entry: `statsView` back to its saved value (or absent, meaning tokens); `toggleKey`/`launcher` untouched.

- [ ] **Step 5: Commit anything the sweep fixed (skip if nothing)**

```bash
git add -A && git commit -m "fix: final limits-view sweep"
```
