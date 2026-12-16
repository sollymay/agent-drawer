// Logic tests for the limit-window functions in Panel.qml.
//
// Panel.qml's helpers are plain functions over a record, so they are tested
// by extracting the production bodies out of the QML file and running them
// under node with a stubbed `root` and `usage` — the tested code is the code
// the shell runs, not a copy of it. Run via tests/test_panel_logic.py.

import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const panelPath = join(dirname(fileURLToPath(import.meta.url)), "..", "Panel.qml");
const panelSource = readFileSync(panelPath, "utf8");

// The panel clock is fixed so expiry is deterministic; the bar path passes
// its own Date.now(), so expired fixtures predate both clocks.
const FIXED_NOW = Date.parse("2026-12-16T12:00:00.000Z");
const PAST = "2026-12-15T00:00:00.000Z";
const FUTURE = "2099-01-01T00:00:00.000Z";

function extractFunction(source, name) {
  const signature = source.indexOf(`function ${name}(`);
  if (signature === -1) throw new Error(`Panel.qml has no function ${name}`);
  const open = source.indexOf("{", signature);
  let depth = 0;
  for (let i = open; i < source.length; i++) {
    if (source[i] === "{") depth++;
    else if (source[i] === "}") {
      depth--;
      if (depth === 0) return source.slice(signature, i + 1);
    }
  }
  throw new Error(`unbalanced braces extracting ${name}`);
}

const NAMES = [
  "statsView", "limitWindows", "limitResetText", "limitResetClock",
  "relativeAgoText", "limitTooltip", "barStatsText", "limitSummary",
];
const extracted = NAMES.map((name) => extractFunction(panelSource, name)).join("\n");
const factory = new Function(
  "root", "usage",
  extracted + "\nreturn {" + NAMES.join(",") + "};",
);

function makeApi(record, opts = {}) {
  const settings = { statsView: opts.statsView };
  const root = {
    nowMs: FIXED_NOW,
    setting: (key, fallback) => (settings[key] !== undefined ? settings[key] : fallback),
  };
  const usage = {
    record,
    loading: opts.loading ?? false,
    formatTokenCount: (n) =>
      n >= 1e6 ? (n / 1e6).toFixed(1) + "M" : n >= 1e3 ? (n / 1e3).toFixed(1) + "K" : String(n),
  };
  const api = factory(root, usage);
  Object.assign(root, api);
  return api;
}

const failures = [];
function check(name, actual, expected) {
  if (actual !== expected) {
    failures.push(`${name}: expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`);
  }
}

// Issue 1: an expired or unparseable window has no reset clock to show, in
// the tooltip's absolute clock and the row's countdown alike.
check("limitResetClock(0) is empty", makeApi(null).limitResetClock(0), "");
check(
  "expired row tooltip has no resets clause",
  makeApi({ limitsStale: false }).limitTooltip({ label: "Rolling (5h)", percent: 0, resetMs: 0 }),
  "0% used",
);

// Issue 2: the bar and the panel give one answer for one window. The bar
// judges expiry against the wall clock it is handed, not the panel's.
{
  const record = {
    limits: [
      { label: "Rolling (5h)", percent: 0.49, resetsAt: PAST },
      { label: "Weekly (7-day)", percent: 0.22, resetsAt: "2026-12-21T00:00:00.000Z" },
    ],
    today: { tokens: 1000 },
  };
  const api = makeApi(record, { statsView: "limits" });
  const rolling = api.limitWindows().find((w) => w.label === "Rolling (5h)");
  check("panel zeroes the expired window", rolling.percent, 0);
  check("panel drops the expired reset time", rolling.resetMs, 0);
  check("bar shows the live window, not the expired one", api.barStatsText(), "22%");
}

// Issue 2 (negatives): a window the panel refuses never reaches the bar.
{
  const record = { limits: [{ label: "Broken", percent: -0.05, resetsAt: FUTURE }] };
  check("a record of only bad windows reads as no data", makeApi(record, { statsView: "limits" }).barStatsText(), "—");
}

// Regression pins: the tokens view and the happy paths stay as they were.
{
  const record = {
    limits: [{ label: "Weekly (7-day)", percent: 0.24, resetsAt: FUTURE }],
    today: { tokens: 102912345 },
  };
  check("tokens view shows today's count", makeApi(record).barStatsText(), "102.9M");
  check("limits view shows the fullest window", makeApi(record, { statsView: "limits" }).barStatsText(), "24%");
  check("live windows count down", makeApi(record).limitResetText(FIXED_NOW + 3720000), "1h 2m");
  check("countdown never goes negative", makeApi(record).limitResetText(FIXED_NOW - 60000), "");
}

// Ruled behavior, pinned so it is not "fixed" back: an unparseable resetsAt
// keeps its percent (Omarchy's own agents panel does the same) but never
// shows a countdown.
{
  const record = { limits: [{ label: "Odd", percent: 0.4, resetsAt: "not a date" }] };
  const api = makeApi(record, { statsView: "limits" });
  check("unparseable resetsAt keeps its percent", api.limitWindows()[0].percent, 0.4);
  check("unparseable resetsAt counts down to nothing", api.limitWindows()[0].resetMs, 0);
}

// Staleness rides the tooltip as a second line.
{
  const record = { limitsStale: true, limitsFetchedAt: FIXED_NOW - 7200000 };
  const tip = makeApi(record).limitTooltip({ label: "Weekly", percent: 0.2, resetMs: 0 });
  check("stale note says when limits were fetched", tip.split("\n")[1], "Limits last updated 2 h ago");
}

if (failures.length > 0) {
  console.error(failures.join("\n"));
  process.exit(1);
}
console.log("panel logic: all checks passed");
