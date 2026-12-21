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

// The bar path reads Date.now() directly, so pin that clock too: otherwise a
// fixture that is live "now" expires the moment the real calendar passes its
// resetsAt -- which is exactly how this suite first went red, five days
// after it was written, on 2026-12-21T00:00:00Z.
Date.now = () => FIXED_NOW;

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
  "relativeAgoText", "limitTooltip", "barStatsText", "barCountTooltip",
  "barLimitChoice", "chooseBarLimit", "windowButtonLabel", "barLimitOptions",
  "displayBarWindow", "limitTier", "parseThemeGreen",
];
const extracted = NAMES.map((name) => extractFunction(panelSource, name)).join("\n");
const factory = new Function(
  "root", "usage",
  extracted + "\nreturn {" + NAMES.join(",") + "};",
);

function makeApi(record, opts = {}) {
  const settings = { statsView: opts.statsView, barLimit: opts.barLimit };
  const root = {
    nowMs: FIXED_NOW,
    setting: (key, fallback) => (settings[key] !== undefined ? settings[key] : fallback),
    writeStringSetting: (key, value) => { root.writes.push([key, value]); },
    writes: [],
  };
  const usage = {
    record,
    loading: opts.loading ?? false,
    formatTokenCount: (n) =>
      n >= 1e6 ? (n / 1e6).toFixed(1) + "M" : n >= 1e3 ? (n / 1e3).toFixed(1) + "K" : String(n),
  };
  const api = factory(root, usage);
  Object.assign(root, api);
  api.writes = root.writes;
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

// Task 1: the bar shows a chosen window, and degrades honestly.
{
  const limits = [
    { label: "Rolling (5h)", percent: 0.17, resetsAt: FUTURE },
    { label: "Weekly (7-day)", percent: 0.26, resetsAt: FUTURE },
    { label: "Monthly", percent: 0.13, resetsAt: FUTURE },
  ];
  check(
    "a pinned window beats the fullest one",
    makeApi({ limits }, { statsView: "limits", barLimit: "Rolling (5h)" }).barStatsText(),
    "17%",
  );
  check(
    "auto still shows the fullest window",
    makeApi({ limits }, { statsView: "limits" }).barStatsText(),
    "26%",
  );
  check(
    "a pinned label absent from the record falls back to the fullest",
    makeApi({ limits }, { statsView: "limits", barLimit: "Session" }).barStatsText(),
    "26%",
  );
  check(
    "a pinned expired window reads zero, not its stored percent",
    makeApi(
      { limits: [
        { label: "Rolling (5h)", percent: 0.49, resetsAt: PAST },
        { label: "Weekly (7-day)", percent: 0.22, resetsAt: FUTURE },
      ] },
      { statsView: "limits", barLimit: "Rolling (5h)" },
    ).barStatsText(),
    "0%",
  );
  const pinned = makeApi(
    { limits: [
      { label: "Rolling (5h)", percent: 0.17, resetsAt: FUTURE },
      { label: "Weekly (7-day)", percent: 0.26, resetsAt: FUTURE },
    ] },
    { statsView: "limits", barLimit: "Rolling (5h)" },
  );
  check(
    "displayBarWindow returns the pinned window itself",
    pinned.displayBarWindow(pinned.limitWindows()).label,
    "Rolling (5h)",
  );
  check(
    "pinned tooltip names the window",
    pinned.barCountTooltip(),
    "Rolling limit. Right click to flip to tokens.",
  );
  check(
    "auto tooltip names the fullest",
    makeApi({ limits }, { statsView: "limits" }).barCountTooltip(),
    "Fullest limit window. Right click to flip to tokens.",
  );
  check("button label trims the parenthetical", pinned.windowButtonLabel("Rolling (5h)"), "Rolling");
  check("button label of nothing reads Limit", pinned.windowButtonLabel(""), "Limit");
  check(
    "options are auto plus the record's windows",
    makeApi({ limits }, { statsView: "limits" }).barLimitOptions().map((o) => o.value).join("|"),
    "auto|Rolling (5h)|Weekly (7-day)|Monthly",
  );
  const chooser = makeApi({ limits }, { statsView: "limits", barLimit: "Monthly" });
  chooser.chooseBarLimit("Monthly");
  check("choosing the current window writes nothing", chooser.writes.length, 0);
  chooser.chooseBarLimit("Rolling (5h)");
  check("choosing another window writes the setting", chooser.writes[0].join("="), "barLimit=Rolling (5h)");
}

// Task 2: tier thresholds. Green below 35%, yellow through 85%, red above.
{
  const api = makeApi(null);
  check("34.9% is green", api.limitTier(0.349), "green");
  check("35% is yellow", api.limitTier(0.35), "yellow");
  check("85% is yellow", api.limitTier(0.85), "yellow");
  check("85.1% is red", api.limitTier(0.86), "red");
  check("negative reads green", api.limitTier(-1), "green");
  check("invalid reads green", api.limitTier(NaN), "green");
}

// Review fix: the theme's green is parsed out of untrusted colors.toml text
// and only a strict #rrggbb value ever comes back.
{
  const api = makeApi(null);
  check("parses the theme green", api.parseThemeGreen('green = "#a6da95"\n'), "#a6da95");
  check("accepts the color2 alias", api.parseThemeGreen('color2 = "#a6da95"\n'), "#a6da95");
  check("first valid line wins", api.parseThemeGreen('green = "garbage"\ngreen = "#00ff00"\n'), "#00ff00");
  check("tolerates a trailing comment", api.parseThemeGreen("green = #a6da95 # the theme's green\n"), "#a6da95");
  check("rejects a short hex", api.parseThemeGreen('green = "#a6da9"\n'), "");
  check("rejects a non-hex value", api.parseThemeGreen('green = "not-a-color"\n'), "");
  check("rejects other keys", api.parseThemeGreen('foreground = "#a6da95"\n'), "");
  check("empty text reads empty", api.parseThemeGreen(""), "");
  check("no green reads empty", api.parseThemeGreen('red = "#ed8796"\nyellow = "#eed49f"\n'), "");
}

if (failures.length > 0) {
  console.error(failures.join("\n"));
  process.exit(1);
}
console.log("panel logic: all checks passed");
