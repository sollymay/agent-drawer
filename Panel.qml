import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

// Bar icon + popup for the agent drawer.
//
// Left click opens this panel. Right click slides the drawer in or out from
// the bar itself, so the drawer is one click away even with no keyboard
// binding in play. Middle click restarts the agent.
//
// The panel is a plain KeyboardPanel: it fades in under the icon and does not
// slide or use a special workspace, which is deliberate — the drawer already
// owns the sliding surface, and a panel that moved would fight it.
Panel {
  id: root
  moduleName: "agent-drawer"
  ipcTarget: "agent-drawer"
  manageIpc: false

  readonly property color foreground: bar ? bar.foreground : Color.foreground
  readonly property color dim: Qt.darker(foreground, 1.5)
  readonly property color urgent: bar ? bar.urgent : Color.urgent
  readonly property color track: Style.selectedFillFor(foreground, Color.accent)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  property bool cursorActive: false

  // The panel's clock. Limit countdowns read from it rather than calling
  // Date.now() inline, so a tick re-renders them; the timer below runs only
  // while the panel is open and there is something to count down.
  property real nowMs: Date.now()

  Timer {
    interval: 60000
    running: root.opened && limitsSection.visible
    repeat: true
    onTriggered: root.nowMs = Date.now()
  }

  Usage {
    id: usage
    settings: root.settings
  }

  // AgentDrawer, not Drawer: QtQuick.Controls already owns that name and
  // wins the import order, which would silently resolve to the control.
  AgentDrawer {
    id: drawer
    bar: root.bar
  }

  // ------------------------------------------------------------------ helpers

  function alpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }
  function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }

  function field(record, name, fallback) {
    if (!record || record[name] === undefined || record[name] === null) return fallback
    return record[name]
  }

  // The record's own reason it has nothing to show, when it has one. A
  // collector that ran fine but found zeros gets the plain wording instead.
  function emptyText() {
    var record = usage.record
    if (!record) return usage.loading ? "Reading usage…" : "No usage data yet."
    if (String(record.note || "") !== "") return String(record.note)
    if (String(record.statusText || "") !== "") return String(record.statusText)
    return root.agentName() + " has no recorded usage yet."
  }

  function heroMeta() {
    var record = usage.record
    if (record && String(record.statusText || "") !== "") return String(record.statusText)
    return root.launcher() === "herdr" ? "Herdr session" : "Default agent"
  }

  function agentName() {
    var record = usage.record
    return record && String(record.agentName || "") !== "" ? String(record.agentName) : "Agent"
  }

  function todayLabel() {
    var record = usage.record
    var day = record && record.today ? record.today : null
    if (!day) return "—"
    return usage.formatTokenCount(Number(day.tokens || 0))
  }

  function isOpenCode() {
    var record = usage.record
    return !!record && String(record.agentId || "") === "opencode"
  }

  function todayDetail() {
    var record = usage.record
    var day = record && record.today ? record.today : null
    if (!day) return ""
    if (root.isOpenCode()) {
      return Number(day.messages || 0) + " replies · "
        + Number(day.sessions || 0) + " session" + (Number(day.sessions || 0) === 1 ? "" : "s")
    }
    var prompts = record ? Number(record.todayPrompts || 0) : 0
    if (prompts > 0) return prompts + " prompt" + (prompts === 1 ? "" : "s") + " today"
    return "No prompts today"
  }

  function weekLabel() {
    var record = usage.record
    var week = record && record.week ? record.week : null
    if (!week) return "—"
    return usage.formatTokenCount(Number(week.tokens || 0))
  }

  function weekDetail() {
    var record = usage.record
    var week = record && record.week ? record.week : null
    if (!week) return ""
    if (root.isOpenCode())
      return Number(week.messages || 0) + " replies · last 7 days"
    var prompts = record ? Number(record.totalPrompts || 0) : 0
    if (prompts > 0) return prompts + " prompt" + (prompts === 1 ? "" : "s") + " this week"
    return "last 7 days"
  }

  function allTimeDetail() {
    var totals = usage.record ? usage.record.totals : null
    var all = usage.record ? usage.record.allTime : null
    if (all && Number(all.sessions || 0) > 0) {
      var count = Number(all.messages || 0)
      var noun = root.isOpenCode() ? "replies" : "prompts"
      return usage.formatTokenCount(count) + " " + noun + " · "
        + Number(all.sessions || 0) + " sessions since " + Number(all.days || 0) + " active days"
    }
    if (totals) return usage.formatTokenCount(Number(totals.tokens || 0)) + " tokens all time"
    return ""
  }

  // ------------------------------------------------------------------ limits

  // What the stats area and the bar readout show. One setting, so the panel's
  // selector and the count text's right click can never disagree with each
  // other or with what the bar says.
  function statsView() {
    return String(root.setting("statsView", "tokens")) === "limits" ? "limits" : "tokens"
  }

  // The record's limit windows, in collector order (5-hour, weekly, monthly).
  // A window whose reset has passed shows empty rather than negative: the
  // record carries a fraction of the window spent, and a past reset means the
  // window has opened again, not that it is fuller than full.
  //
  // The clock is a parameter because two surfaces read these on two clocks:
  // the panel counts down against its own ticking `nowMs`, while the bar
  // renders with the panel closed and needs the wall clock handed in.
  function limitWindows(nowMs) {
    var now = isFinite(Number(nowMs)) ? Number(nowMs) : root.nowMs
    var raw = usage.record && usage.record.limits ? usage.record.limits : []
    var out = []
    for (var i = 0; i < raw.length; i++) {
      var entry = raw[i] || {}
      var percent = Number(entry.percent)
      if (!isFinite(percent) || percent < 0) continue
      var resetMs = new Date(String(entry.resetsAt || "")).getTime()
      var expired = isFinite(resetMs) && resetMs <= now
      out.push({
        label: String(entry.label || ""),
        percent: expired ? 0 : percent,
        resetMs: expired || !isFinite(resetMs) ? 0 : resetMs,
      })
    }
    return out
  }

  // "12h 34m" style countdown against the panel's own clock. Empty when there
  // is nothing in the future to count down to.
  function limitResetText(resetMs) {
    var ms = Number(resetMs) - root.nowMs
    if (!(ms > 0)) return ""
    var minutes = Math.max(1, Math.floor(ms / 60000))
    var hours = Math.floor(minutes / 60)
    var days = Math.floor(hours / 24)
    if (days > 0) return days + "d " + (hours % 24) + "h"
    if (hours > 0) return hours + "h " + (minutes % 60) + "m"
    return minutes + "m"
  }

  // The absolute moment a window reopens, local time, for tooltips. Nothing
  // in the past — an expired window has reopened, so it has no clock to show.
  function limitResetClock(resetMs) {
    if (!(Number(resetMs) > 0)) return ""
    var date = new Date(Number(resetMs))
    if (isNaN(date.getTime())) return ""
    var months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
                  "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    function pad(n) { return String(n).padStart(2, "0") }
    return date.getDate() + " " + months[date.getMonth()] + " "
      + pad(date.getHours()) + ":" + pad(date.getMinutes())
  }

  // "3 h ago" style age, for the stale note.
  function relativeAgoText(thenMs) {
    var ms = root.nowMs - Number(thenMs)
    if (!(ms > 0)) return "just now"
    var minutes = Math.floor(ms / 60000)
    if (minutes < 1) return "just now"
    if (minutes < 60) return minutes + " min ago"
    var hours = Math.floor(minutes / 60)
    if (hours < 24) return hours + " h ago"
    return Math.floor(hours / 24) + " d ago"
  }

  function limitTooltip(window) {
    if (!window) return ""
    var line = Math.round(Number(window.percent) * 100) + "% used"
    var clock = root.limitResetClock(Number(window.resetMs))
    if (clock !== "") line += " · resets " + clock
    var lines = [line]
    var record = usage.record
    // Kept numbers, not live ones: say so rather than let a stale percent
    // read as the window's state right now.
    if (record && record.limitsStale === true) {
      var fetchedAt = Number(record.limitsFetchedAt || 0)
      lines.push("Limits last updated " + (fetchedAt > 0 ? root.relativeAgoText(fetchedAt) : "a while ago"))
    }
    return lines.join("\n")
  }

  function limitsEmptyText() {
    if (!usage.record) return usage.loading ? "Reading usage…" : "No limit data yet."
    if (usage.loading) return "Reading usage…"
    return root.agentName() + " has no limit windows recorded. Omarchy's agents panel fetches them when it runs."
  }

  // The plan the windows belong to, when the record says one: the tier is
  // what sizes the limits, so it rides beside the header rather than the hero.
  function limitTierText() {
    var tier = String(root.field(usage.record, "tierLabel", ""))
    return tier !== "" ? tier + " plan" : ""
  }

  // Which window the bar count shows: "auto" (the fullest) or a window's
  // label, pinned from the limits view. Label-keyed so the choice survives
  // agent switches; a label that vanishes falls back to auto.
  function barLimitChoice() {
    return String(root.setting("barLimit", "auto"))
  }

  function chooseBarLimit(value) {
    if (value === root.barLimitChoice()) return
    root.writeStringSetting("barLimit", value)
  }

  // Button-length label: the parenthetical is detail the row already shows,
  // and "Rolling" fits where "Rolling (5h)" crowds.
  function windowButtonLabel(label) {
    var plain = String(label || "").replace(/\s*\(.*\)\s*/, "").trim()
    return plain === "" ? "Limit" : plain
  }

  function barLimitOptions() {
    var options = [{ value: "auto", label: "Auto" }]
    var windows = root.limitWindows(Date.now())
    for (var i = 0; i < windows.length; i++)
      options.push({ value: windows[i].label, label: root.windowButtonLabel(windows[i].label) })
    return options
  }

  // The window the bar answers for: the pinned one when the record still has
  // it, else the fullest — the one that stops the next prompt.
  function displayBarWindow(windows) {
    if (!windows || !windows.length) return null
    var choice = root.barLimitChoice()
    if (choice !== "auto") {
      for (var i = 0; i < windows.length; i++) {
        if (windows[i].label === choice) return windows[i]
      }
    }
    var best = windows[0]
    for (var j = 1; j < windows.length; j++) {
      if (Number(windows[j].percent) > Number(best.percent)) best = windows[j]
    }
    return best
  }

  // The displayed window's percent, for the count's tier colour. -1 when the
  // bar is not showing a limit at all.
  function barLimitPercent() {
    if (root.statsView() !== "limits") return -1
    var window = root.displayBarWindow(root.limitWindows(Date.now()))
    return window ? Number(window.percent) : -1
  }

  // The traffic-light tier a window's fill belongs to. The user's brackets:
  // green below 35, yellow through 85, red above. Invalid input reads green —
  // the calmest wrong answer, and one limitWindows never produces anyway.
  function limitTier(percent) {
    var p = Number(percent)
    if (!isFinite(p) || p < 0.35) return "green"
    if (p <= 0.85) return "yellow"
    return "red"
  }

  // The theme's green out of its colors.toml text, validated: only a strict
  // #rrggbb value ever comes back, so an unreadable or hand-edited theme
  // degrades to the accent fallback rather than an invalid colour. The file
  // is untrusted input like any other the plugin reads.
  function parseThemeGreen(text) {
    var lines = String(text || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var match = lines[i].match(/^\s*(green|color2)\s*=\s*["']?(#[0-9A-Fa-f]{6})["']?\s*(?:#.*)?$/)
      if (match) return match[2]
    }
    return ""
  }

  // The theme's own green, which the shell's colour API does not expose:
  // Color.qml derives urgent from red and warning from yellow, but nothing
  // carries green. Read the same file it reads, the same way; a theme switch
  // rewrites it, and onFileChanged reloads so the tiers recolour live.
  readonly property string themeColorsPath: (Quickshell.env("XDG_STATE_HOME")
    || Quickshell.env("HOME") + "/.local/state") + "/omarchy/current/theme/colors.toml"
  property string themeGreenRaw: ""

  FileView {
    id: themeColors
    path: root.themeColorsPath
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: root.themeGreenRaw = root.parseThemeGreen(text())
    onLoadFailed: root.themeGreenRaw = ""
    onFileChanged: reload()
  }

  function limitTierColor(percent) {
    var tier = root.limitTier(percent)
    if (tier === "red") return Color.urgent
    if (tier === "yellow") return Color.warning
    if (root.themeGreenRaw !== "") {
      var hex = root.themeGreenRaw
      return Qt.rgba(parseInt(hex.slice(1, 3), 16) / 255,
                     parseInt(hex.slice(3, 5), 16) / 255,
                     parseInt(hex.slice(5, 7), 16) / 255, 1)
    }
    // A theme with no green of its own falls back to the theme's identity
    // colour rather than a hardcoded one.
    return Color.accent
  }

  // `provider/model` from the collector, reduced to the model half so a row
  // reads "big-pickle" rather than "opencode/big-pickle".
  function modelName(row) {
    return usage.friendlyModelName(row ? row.id : "")
  }

  function weekPeak() {
    var days = usage.record && usage.record.days ? usage.record.days : []
    var peak = 0
    for (var i = 0; i < days.length; i++) peak = Math.max(peak, Number(days[i].tokens || 0))
    return peak
  }

  function dayName(date) {
    var parsed = new Date(String(date || "") + "T00:00:00")
    if (isNaN(parsed.getTime())) return String(date || "")
    return ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][parsed.getDay()]
  }

  function isToday(date) {
    var now = new Date()
    var today = now.getFullYear() + "-"
      + String(now.getMonth() + 1).padStart(2, "0") + "-"
      + String(now.getDate()).padStart(2, "0")
    return String(date || "") === today
  }

  function dayLabel(day) {
    return isToday(day ? day.date : "") ? "Today" : dayName(day ? day.date : "")
  }

  function dayTooltip(day) {
    if (!day) return ""
    var parsed = new Date(String(day.date) + "T00:00:00")
    var label = isNaN(parsed.getTime()) ? String(day.date) : dayName(day.date)
    var detail = label + " · " + usage.formatTokenCount(Number(day.tokens || 0)) + " tokens"
    if (root.isOpenCode())
      detail += " · " + Number(day.messages || 0) + " replies"
    return detail
  }

  function modelTooltip(row) {
    if (!row) return ""
    var tokens = usage.formatTokenCount(Number(row.tokens || 0)) + " tokens"
    if (root.isOpenCode())
      return Number(row.messages || 0) + " replies · " + tokens + " all time"
    return tokens + " all time"
  }

  function drawerStateText() {
    if (drawer.busy) return "Working…"
    if (drawer.phase === "missing") return "Not running"
    return drawer.isOpen ? "Open" : "Hidden"
  }

  // What the drawer's window is, named after whatever it was launched with.
  // Both keep running when hidden, but only Herdr's session survives its
  // window, so the wording does not promise more than the launcher delivers.
  function drawerLabel() {
    var name = root.launcher() === "herdr" ? "Herdr window" : "Agent window"
    return drawer.running ? name : name + " not running"
  }

  function footerText() {
    var parts = []
    var record = usage.record
    if (record && String(record.source || "") !== "")
      parts.push("source: " + String(record.source))
    if (usage.error !== "") parts.push(usage.error)
    return parts.join(" · ")
  }

  // ------------------------------------------------------------------ settings

  function writeSetting(key, value) {
    if (settingsWriter.running) return
    settingsWriter.command = ["omarchy", "bar", "set", "agent-drawer", key, String(value), "--json"]
    settingsWriter.running = true
  }

  // `omarchy bar set --json` wants a JSON value, so a string has to be quoted
  // or the command rejects it as malformed.
  function writeStringSetting(key, value) {
    if (settingsWriter.running) return
    settingsWriter.command = ["omarchy", "bar", "set", "agent-drawer", key, JSON.stringify(String(value)), "--json"]
    settingsWriter.running = true
  }

  // ------------------------------------------------------------------ launcher

  // What the drawer runs. The keys are the manifest's enum values; the labels
  // are what the panel says, so the script never has to match on prose.
  readonly property var launcherOptions: [
    { value: "agent", label: "Default agent", tooltip: "Your default Omarchy agent. Hiding keeps it running; closing the window ends it." },
    { value: "herdr", label: "Herdr", tooltip: "Your persistent Herdr session. Its server keeps the panes running even after this window closes." }
  ]

  // The two things the stats area can show. Written through the same setting
  // the bar readout follows, so a choice here is a choice there too.
  readonly property var statsViewOptions: [
    { value: "tokens", label: "Usage", tooltip: "Today's and this week's tokens, by day and model." },
    { value: "limits", label: "Limits", tooltip: "How full the 5-hour, weekly and monthly limit windows are." }
  ]

  function launcher() {
    return String(root.setting("launcher", "agent")) === "herdr" ? "herdr" : "agent"
  }

  // The command is fixed when the terminal launches, so a choice here applies to
  // the next window. Restart in the row below replaces it — for Herdr that is a
  // reattach, because the panes live in its server rather than in this client.
  function chooseLauncher(value) {
    if (value === root.launcher()) return
    root.writeStringSetting("launcher", value)
  }

  function chooseStatsView(value) {
    if (value === root.statsView()) return
    root.writeStringSetting("statsView", value)
  }

  Process {
    id: settingsWriter
    running: false
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: if (text.trim() !== "") console.warn("agent-drawer", text.trim())
    }
  }

  // The bind script owns the Hyprland side, so the panel asks it to apply,
  // suspend or put back rather than editing bindings.lua itself.
  readonly property string bindPath: Qt.resolvedUrl("bin/agent-drawer-bind")

  Process {
    id: shortcutBinder
    running: false
    command: [root.bindPath, "apply"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var out = text.trim()
        if (out !== "")
          root.keyStatus = out.charAt(0).toUpperCase() + out.slice(1)
      }
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (text.trim() === "") return
        root.keyStatus = text.trim().split("\n").pop()
        root.keyStatusIsError = true
      }
    }
  }

  Process {
    id: shortcutSuspender
    running: false
    command: [root.bindPath, "suspend"]
  }

  // Recovery for a recording that was abandoned rather than finished.
  //
  // Arming lifts the live binding so the shortcut in force cannot swallow the
  // key press being recorded. That leaves one bad case: the panel goes away
  // first, through a click outside or a workspace change, and nothing ever puts
  // the binding back. The shortcut then silently does nothing, which is the
  // worst way for this to fail. The script writes a marker while a binding is
  // lifted, and this puts it back on the next open or close. It is a no-op when
  // no recording is outstanding, so it costs nothing in the normal case.
  Process {
    id: shortcutHealer
    running: false
    command: [root.bindPath, "heal"]
  }

  // Listens for the shortcut being recorded. Focus only matters while armed,
  // and it is handed back afterwards so the panel's own keys keep working.
  //
  // The item stays visible: Qt will not give an invisible item the focus that
  // receiving key events requires. It is one transparent pixel, so it costs
  // nothing and is not seen.
  Item {
    id: shortcutCatcher
    width: 1
    height: 1
    opacity: 0
    focus: root.recordingKey

    Keys.priority: Keys.BeforeItem
    Keys.onPressed: function(event) {
      if (!root.recordingKey) return
      event.accepted = true

      if (event.key === Qt.Key_Escape) {
        root.cancelShortcut()
        return
      }

      var combo = root.comboFromEvent(event)
      if (combo === "") {
        root.keyStatusIsError = true
        root.keyStatus = "Press a key with a modifier, such as SUPER + SHIFT + A"
        return
      }

      root.applyShortcut(combo)
    }
  }

  // Both sliders are a fraction of whichever monitor the drawer opens on, so the
  // same setting reads the same on a laptop panel and on a 4K display.
  function percentLabel(value) {
    return Math.round(Number(value) || 0) + "% of screen"
  }

  function secondsLabel(value) {
    var n = Number(value) || 0
    if (n >= 3600) return (n / 3600).toFixed(n % 3600 === 0 ? 0 : 1) + " h"
    if (n >= 60) return Math.round(n / 60) + " min"
    return n + " s"
  }

  // A finished drag writes once; `moved` fires on every pixel of travel.
  function persist(key, value) {
    root.writeSetting(key, value)
  }

  // ------------------------------------------------------------------ shortcut

  readonly property string defaultToggleKey: "SUPER + SHIFT + A"

  // Armed while waiting for a key press, and the capture item holds focus for
  // exactly that long.
  property bool recordingKey: false
  property string keyStatus: ""
  property bool keyStatusIsError: false

  function toggleKey() {
    return String(root.setting("toggleKey", root.defaultToggleKey))
  }

  // What the row shows: the shortcut, or the fact that there isn't one. An
  // empty value is the deliberate "off" state, not a missing setting, so it
  // reads differently from the default rather than as an empty field.
  function shortcutLabel() {
    var key = root.toggleKey().trim()
    return key === "" ? "Not bound" : key
  }

  // The words for keys that have no single character, so the captured value is
  // something Hyprland recognises rather than whatever Qt calls it.
  function namedKey(key) {
    if (key >= Qt.Key_F1 && key <= Qt.Key_F24) return "F" + (key - Qt.Key_F1 + 1)
    switch (key) {
      case Qt.Key_Escape: return "ESCAPE"
      case Qt.Key_Return:
      case Qt.Key_Enter: return "RETURN"
      case Qt.Key_Space: return "SPACE"
      case Qt.Key_Tab: return "TAB"
      case Qt.Key_Backspace: return "BACKSPACE"
      case Qt.Key_Delete: return "DELETE"
      case Qt.Key_Insert: return "INSERT"
      case Qt.Key_Home: return "HOME"
      case Qt.Key_End: return "END"
      case Qt.Key_PageUp: return "PAGE_UP"
      case Qt.Key_PageDown: return "PAGE_DOWN"
      case Qt.Key_Minus: return "MINUS"
      case Qt.Key_Equal: return "EQUAL"
      case Qt.Key_BracketLeft: return "BRACKETLEFT"
      case Qt.Key_BracketRight: return "BRACKETRIGHT"
      case Qt.Key_Semicolon: return "SEMICOLON"
      case Qt.Key_Apostrophe: return "APOSTROPHE"
      case Qt.Key_QuoteLeft: return "GRAVE"
      case Qt.Key_Backslash: return "BACKSLASH"
      case Qt.Key_Comma: return "COMMA"
      case Qt.Key_Period: return "PERIOD"
      case Qt.Key_Slash: return "SLASH"
    }
    return ""
  }

  // Turn a key press into the "SUPER + SHIFT + A" form the panel stores.
  // Returns "" for a key with no Hyprland name, so the caller can say so
  // instead of writing a shortcut that would silently never fire.
  function comboFromEvent(event) {
    var key = root.namedKey(event.key)
    if (key === "") {
      var text = String(event.text || "")
      key = text.length === 1 && /[a-z0-9]/i.test(text) ? text.toUpperCase() : ""
    }
    if (key === "") return ""

    var parts = []
    if (event.modifiers & Qt.MetaModifier) parts.push("SUPER")
    if (event.modifiers & Qt.ControlModifier) parts.push("CTRL")
    if (event.modifiers & Qt.AltModifier) parts.push("ALT")
    if (event.modifiers & Qt.ShiftModifier) parts.push("SHIFT")
    // A shortcut with no modifier at all would swallow a bare letter, so it is
    // refused rather than accepted and immediately regretted.
    if (parts.length === 0) return ""
    parts.push(key)
    return parts.join(" + ")
  }

  // The line under the drawer buttons that explains what the shortcut does. With
  // no shortcut there is nothing to explain, so it says the other true thing
  // instead of naming a key that does nothing.
  function shortcutHint() {
    var key = root.toggleKey().trim()
    if (key === "")
      return "Hiding keeps the agent running. No toggle shortcut is set."
    return key.replace(/ \+ /g, "+") + " toggles the drawer from anywhere. Hiding keeps the agent running."
  }

  // Persist the shortcut and hand it to the script that owns the binding. The
  // value goes as an argument rather than being read back from the settings
  // file, because that write is a separate process and reading it here would
  // race it into binding the previous shortcut.
  function applyShortcut(value) {
    root.recordingKey = false
    root.keyStatusIsError = false
    root.writeStringSetting("toggleKey", value)
    shortcutBinder.arguments = [value]
    shortcutBinder.running = true
    // Hand the keyboard back to the panel now rather than when the script
    // finishes, so a slow Hyprland reload cannot swallow the next key press.
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function armShortcut() {
    root.keyStatus = ""
    root.recordingKey = true
    // The shortcut in force would fire instead of reaching the panel, so lift
    // it for as long as the panel is listening.
    shortcutSuspender.running = true
    shortcutCatcher.forceActiveFocus()
  }

  function cancelShortcut() {
    // Only a recording in progress needs undoing. Cancelling an idle panel must
    // not rewrite the setting or reload Hyprland, so this returns early.
    if (!root.recordingKey) return
    root.applyShortcut(root.toggleKey())
    root.keyStatus = "Unchanged"
  }

  // ------------------------------------------------------------- bar contents

  // The bar names the agent the drawer will actually launch, so switching the
  // default agent is visible without opening the panel.
  //
  // These are Nerd Font marks written as codepoints so the mapping is
  // checkable, and checked against the bar's own font. They are the fallback for
  // agents with no asset: a glyph that is not quite the agent's identity still
  // beats borrowing another agent's mark, which would be a lie about what is
  // about to open.
  readonly property var agentGlyphs: ({
    "opencode": "\uf0233",
    "claude": "\uf0316",
    "codex": "\uf0317",
    "gemini": "\uf0318",
    "copilot": "\uf0314",
  })

  readonly property string fallbackGlyph: "\uf0a29"

  function agentId() {
    return String(root.field(usage.record, "agentId", "")).toLowerCase()
  }

  // A real mark beats a substitute: assets/opencode.svg is OpenCode's own logo,
  // and no Nerd Font glyph is a convincing stand-in for it. Candidates resolve
  // by convention, so dropping assets/<id>.svg in is all a new agent needs.
  // Marks that work on both surfaces ship a -light twin for light ones.
  function agentIconCandidates() {
    var id = root.agentId()
    if (!id) return []
    var candidates = []
    if (root.colorLuminance(Color.background) >= 0.5)
      candidates.push(Qt.resolvedUrl("assets/" + id + "-light.svg"))
    candidates.push(Qt.resolvedUrl("assets/" + id + ".svg"))
    return candidates
  }

  function colorChannelLuminance(value) {
    var channel = Number(value)
    if (!isFinite(channel)) return 0
    return channel <= 0.03928 ? channel / 12.92 : Math.pow((channel + 0.055) / 1.055, 2.4)
  }

  function colorLuminance(color) {
    if (!color) return 0
    return 0.2126 * root.colorChannelLuminance(color.r)
      + 0.7152 * root.colorChannelLuminance(color.g)
      + 0.0722 * root.colorChannelLuminance(color.b)
  }

  function agentGlyph() {
    var glyph = root.agentGlyphs[root.agentId()]
    return glyph !== undefined ? glyph : root.fallbackGlyph
  }

  // What the count beside the icon says: the chosen view's headline number.
  // Tokens stay blank until the collector has answered, rather than 0, which
  // would claim the agent has never been used; limits fall back to the same
  // em dash when the record has none. The bar and the panel share
  // limitWindows(), so one window can never read two ways; the bar hands it
  // the wall clock because the panel's own only ticks while it is open.
  function barStatsText() {
    var record = usage.record
    if (root.statsView() === "limits") {
      var window = root.displayBarWindow(root.limitWindows(Date.now()))
      if (!window) return usage.loading ? "" : "—"
      return Math.round(Number(window.percent) * 100) + "%"
    }
    var today = record ? record.today : null
    if (!today) return usage.loading ? "" : "—"
    return usage.formatTokenCount(Number(today.tokens || 0))
  }

  // What hovering the count explains: the number's meaning and the flip.
  // A pinned window the record no longer has is not named — the bar is
  // showing the fullest, and the tooltip says what is true on screen.
  function barCountTooltip() {
    if (root.statsView() === "limits") {
      var window = root.displayBarWindow(root.limitWindows(Date.now()))
      if (window && root.barLimitChoice() === window.label)
        return root.windowButtonLabel(window.label) + " limit. Right click to flip to tokens."
      return "Fullest limit window. Right click to flip to tokens."
    }
    return "Tokens used today. Right click to flip to limit windows."
  }

  // Right click on the count flips the view: the same setting the panel's
  // selector writes, so the bar and the panel can never disagree.
  function flipStatsView() {
    root.writeStringSetting("statsView", root.statsView() === "tokens" ? "limits" : "tokens")
  }

  // One set of button behaviour for the icon and the count beside it, so the
  // whole widget is the same button rather than an icon with a dead label.
  function handlePress(buttonCode) {
    if (buttonCode === Qt.RightButton) drawer.toggle()
    else if (buttonCode === Qt.MiddleButton) drawer.restart()
    else root.toggle()
  }

  visible: true
  implicitWidth: row.implicitWidth
  implicitHeight: row.implicitHeight

  // Runs on both edges, not just on open.
  //
  // Recording a shortcut lifts the live binding so the key can reach the panel
  // instead of firing the drawer. Anything that closes the panel without a key
  // being captured — a click outside, a workspace change, Escape at the wrong
  // moment — would otherwise leave the shortcut silently dead, so closing always
  // cancels an armed recording and always asks the script to heal.
  onOpenedChanged: {
    shortcutHealer.running = true
    if (!opened) {
      root.cancelShortcut()
      return
    }
    cursorActive = false
    root.nowMs = Date.now()
    usage.refresh()
    drawer.pollStatus()
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  IpcHandler {
    target: root.ipcTarget
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function refresh(): string { usage.refresh(); drawer.pollStatus(); return "ok" }
    function drawerToggle(): string { drawer.toggle(); return "ok" }
    function drawerShow(): string { drawer.show(); return "ok" }
    function drawerHide(): string { drawer.hide(); return "ok" }
    function drawerRestart(): string { drawer.restart(); return "ok" }
    // Distinct from the base class's open/close/toggle. The base Panel registers
    // those names on this same target, and whichever handler Quickshell resolves
    // first wins, so a plain `open` here was silently answered by the disabled
    // base handler and the panel never appeared.
    function panelOpen(): void { root.open() }
    function panelClose(): void { root.close() }
  }

  // The count sits at the shell's own figure gap from the icon's ink — the
  // same Style.space(6) BarIconButton's label machinery uses — so the icon
  // slot's dead right half is cancelled rather than paid twice. Clamped at
  // zero: a theme whose slot has no padding degrades to the plain gap.
  readonly property real countGap: Math.max(0,
    Style.space(6) - (Style.bar.iconSlot - Style.bar.iconCanvas) / 2)

  // The icon and the count beside it are one button. The Row owns the bar slot's
  // width, so the count does not need the panel open to be readable and the
  // panel does not change shape when it is.
  Row {
    id: row
    spacing: root.countGap

    BarIconButton {
      id: button
      bar: root.bar
      active: drawer.isOpen
      tooltipText: "Left click opens the panel. Right click slides the drawer in or out. Middle click restarts it."
      onPressed: function(buttonCode) { root.handlePress(buttonCode) }

      iconComponent: Component {
        Item {
          id: mark
          readonly property var candidates: root.agentIconCandidates()
          // Provider objects are rebuilt on every refresh, which churns the
          // array's identity without changing its content. Restart the fallback
          // walk only when the URLs change: re-pointing source at a URL whose
          // load already failed emits no statusChanged, so an identity-only
          // reset would strand the walker on a missing -light twin.
          readonly property string candidatesKey: candidates.join("\n")
          property int candidateIndex: 0
          onCandidatesKeyChanged: candidateIndex = 0

          Image {
            id: markImage
            anchors.fill: parent
            source: mark.candidateIndex < mark.candidates.length ? mark.candidates[mark.candidateIndex] : ""
            sourceSize.width: Style.bar.iconCanvas * 2
            sourceSize.height: Style.bar.iconCanvas * 2
            fillMode: Image.PreserveAspectFit
            // Advancing source from inside its own status change trips the
            // binding-loop detector; defer the step one tick.
            onStatusChanged: if (status === Image.Error && mark.candidateIndex < mark.candidates.length)
              Qt.callLater(function() { mark.candidateIndex++ })
          }

          Text {
            anchors.fill: parent
            textFormat: Text.PlainText
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            visible: markImage.status !== Image.Ready
            text: root.agentGlyph()
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.bar.iconFont
          }
        }
      }
    }

    Text {
      id: barTokens
      text: root.barStatsText()
      // Dimmed against the foreground so the count reads as a readout beside the
      // button rather than as a second control. It takes the active tint while
      // the drawer is open: the icon is a fixed-colour asset and cannot. While
      // it shows a limit it takes the window's tier colour instead.
      color: root.statsView() === "limits" && root.barLimitPercent() >= 0
        ? root.limitTierColor(root.barLimitPercent())
        : (button.active && button.useActiveColor ? button.activeColor : root.dim)
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      // Row places children by their top edge, so centre the text against the
      // row's own height rather than anchoring it inside a positioner.
      height: row.implicitHeight
      verticalAlignment: Text.AlignVCenter

      // The count's own target: left click still opens the panel, but right
      // click flips what the count says rather than sliding the drawer — the
      // icon keeps that. Hover says which is which.
      MouseArea {
        id: barCountMouse
        anchors.fill: parent
        hoverEnabled: true
        onPressed: function(mouse) {
          if (mouse.button === Qt.RightButton) root.flipStatsView()
          else root.handlePress(mouse.button)
        }
        onEntered: if (root.bar) root.bar.showTooltip(barCountMouse, root.barCountTooltip())
        onExited: if (root.bar) root.bar.hideTooltip(barCountMouse)
      }
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(column.implicitHeight, Style.space(700))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      // While a shortcut is being recorded the panel's own keys would close it
      // or run a command out from under the key press being recorded.
      blocked: root.recordingKey

      onMoveRequested: function(dx, dy) {
        if (dy !== 0)
          panelFlick.contentY = root.clamp(panelFlick.contentY + dy * Style.space(56), 0,
                                           Math.max(0, panelFlick.contentHeight - panelFlick.height))
      }
      onActivateRequested: usage.refresh()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) {
        if (t === "r" || t === "R") usage.refresh()
        else if (t === "d" || t === "D") drawer.toggle()
      }

      Flickable {
        id: panelFlick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: column
          width: panelFlick.width
          spacing: Style.space(12)

          // ---------- Hero: what this is ----------
          PanelHero {
            width: parent.width
            title: root.agentName()
            meta: root.heroMeta()
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          // ---------- Usage / Limits ----------
          // What the stats area below shows. One setting with the bar
          // readout, so the two can never disagree.
          Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Style.spacing.md

            Repeater {
              model: root.statsViewOptions

              Button {
                required property var modelData
                text: modelData.label
                tooltipText: modelData.tooltip
                selected: root.statsView() === modelData.value
                hasCursor: root.cursorActive
                bordered: true
                foreground: root.foreground
                fontFamily: root.fontFamily
                fontSize: Style.font.caption
                onClicked: root.chooseStatsView(modelData.value)
              }
            }
          }

          // ---------- Today / this week ----------
          Row {
            visible: root.statsView() === "tokens"
            width: parent.width
            spacing: Style.spacing.md

            StatTile {
              width: (parent.width - parent.spacing) / 2
              label: "TODAY"
              value: root.todayLabel()
              detail: root.todayDetail()
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            StatTile {
              width: (parent.width - parent.spacing) / 2
              label: "THIS WEEK"
              value: root.weekLabel()
              detail: root.weekDetail()
              foreground: root.foreground
              fontFamily: root.fontFamily
            }
          }

          // Nothing recorded yet, or the collector had something to say about
          // why. Either way it replaces the charts rather than showing zeros.
          Text {
            textFormat: Text.PlainText
            visible: root.statsView() === "tokens"
              && (!usage.hasRecord || usage.record.available === false)
            width: parent.width
            topPadding: Style.space(8)
            text: root.emptyText()
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
          }

          // ---------- Limits ----------
          PanelSeparator {
            visible: limitsSection.visible
            foreground: root.foreground
          }

          Column {
            id: limitsSection
            visible: root.statsView() === "limits"
            width: parent.width
            spacing: Style.space(8)

            Item {
              width: parent.width
              implicitHeight: Math.max(limitsHeader.implicitHeight, limitsTier.implicitHeight)

              PanelSectionHeader {
                id: limitsHeader
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "LIMITS"
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              Text {
                id: limitsTier
                textFormat: Text.PlainText
                visible: text !== ""
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: root.limitTierText()
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }
            }

            // Which window the bar count answers for. Auto keeps the
            // fullest; a pin survives agent switches by label.
            Item {
              width: parent.width
              implicitHeight: Math.max(barLimitLabel.implicitHeight, barLimitChoiceRow.implicitHeight)

              Text {
                id: barLimitLabel
                textFormat: Text.PlainText
                text: "Bar shows"
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
              }

              Row {
                id: barLimitChoiceRow
                spacing: Style.space(6)
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter

                Repeater {
                  model: root.barLimitOptions()

                  Button {
                    required property var modelData
                    text: modelData.label
                    selected: root.barLimitChoice() === modelData.value
                    hasCursor: root.cursorActive
                    bordered: true
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                    fontSize: Style.font.caption
                    onClicked: root.chooseBarLimit(modelData.value)
                  }
                }
              }
            }

            Text {
              textFormat: Text.PlainText
              visible: root.limitWindows().length === 0
              width: parent.width
              topPadding: Style.space(8)
              text: root.limitsEmptyText()
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              horizontalAlignment: Text.AlignHCenter
              wrapMode: Text.WordWrap
            }

            Repeater {
              model: root.limitWindows()

              LimitRow {
                required property var modelData
                window: modelData
                width: limitsSection.width
              }
            }
          }

          // ---------- Tokens by day ----------
          PanelSeparator {
            visible: chart.visible
            foreground: root.foreground
          }

          Column {
            id: chart
            visible: usage.hasRecord && usage.record.available === true && root.statsView() === "tokens"
            width: parent.width
            spacing: Style.space(8)

            readonly property var days: usage.record && usage.record.days ? usage.record.days : []
            readonly property real peak: Math.max(1, root.weekPeak())

            PanelSectionHeader {
              width: parent.width
              text: "TOKENS BY DAY"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Repeater {
              model: chart.days

              DayRow {
                required property var modelData
                width: chart.width
                day: modelData
                ratio: Number(modelData.tokens || 0) / chart.peak
                today: root.isToday(modelData.date)
              }
            }
          }

          // ---------- Tokens by model ----------
          PanelSeparator {
            visible: modelSection.visible
            foreground: root.foreground
          }

          Column {
            id: modelSection
            visible: usage.hasRecord && usage.record.models && usage.record.models.length > 0
              && root.statsView() === "tokens"
            width: parent.width
            spacing: Style.space(8)

            PanelSectionHeader {
              width: parent.width
              text: "TOKENS BY MODEL"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Repeater {
              model: usage.record ? usage.record.models : []

              ModelRow {
                required property var modelData
                width: modelSection.width
                row: modelData
                share: Number(modelData.tokens || 0) / Math.max(1, usage.record.models[0].tokens)
              }
            }
          }

          // ---------- Drawer ----------
          PanelSeparator {
            visible: drawerSection.visible
            foreground: root.foreground
          }

          Column {
            id: drawerSection
            width: parent.width
            spacing: Style.space(10)

            PanelSectionHeader {
              width: parent.width
              text: "DRAWER"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Item {
              width: parent.width
              implicitHeight: Math.max(drawerState.implicitHeight, drawerValue.implicitHeight)

              Text {
                id: drawerState
                textFormat: Text.PlainText
                text: root.drawerLabel()
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                id: drawerValue
                textFormat: Text.PlainText
                text: root.drawerStateText()
                color: drawer.isOpen ? root.foreground : root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: drawer.isOpen
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            // What the window runs. Above Show/Restart because it is what those
            // buttons operate on. The command is fixed when the terminal
            // launches, so this says plainly that Restart is what applies it.
            Column {
              width: parent.width
              spacing: Style.space(2)

              Item {
                width: parent.width
                implicitHeight: Math.max(launchLabel.implicitHeight, launchChoice.implicitHeight)

                Text {
                  id: launchLabel
                  textFormat: Text.PlainText
                  text: "Runs"
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                }

                // A Row of Buttons rather than qs.Ui's ButtonGroup: that name
                // belongs to QtQuick.Controls, which wins the import order and
                // is a non-visual type — the same collision that makes this
                // file use AgentDrawer rather than Drawer.
                Row {
                  id: launchChoice
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.spacing.md

                  Repeater {
                    model: root.launcherOptions

                    Button {
                      required property var modelData
                      text: modelData.label
                      tooltipText: modelData.tooltip
                      selected: root.launcher() === modelData.value
                      hasCursor: root.cursorActive
                      bordered: true
                      foreground: root.foreground
                      fontFamily: root.fontFamily
                      fontSize: Style.font.caption
                      onClicked: root.chooseLauncher(modelData.value)
                    }
                  }
                }
              }

              Text {
                textFormat: Text.PlainText
                width: parent.width
                text: "Takes effect on Restart, or when the drawer next launches."
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                wrapMode: Text.WordWrap
              }
            }

            Row {
              width: parent.width
              spacing: Style.spacing.md

              Button {
                width: (parent.width - parent.spacing * 2) / 3
                text: drawer.isOpen ? "Hide" : "Show"
                selected: drawer.isOpen
                hasCursor: root.cursorActive
                bordered: true
                enabled: !drawer.busy
                foreground: root.foreground
                fontFamily: root.fontFamily
                fontSize: Style.font.bodySmall
                onClicked: drawer.isOpen ? drawer.hide() : drawer.show()
              }

              Button {
                width: (parent.width - parent.spacing * 2) / 3
                text: "Restart"
                hasCursor: root.cursorActive
                bordered: true
                enabled: !drawer.busy && drawer.running
                foreground: root.foreground
                fontFamily: root.fontFamily
                fontSize: Style.font.bodySmall
                onClicked: drawer.restart()
              }

              Button {
                width: (parent.width - parent.spacing * 2) / 3
                // Sliders write shell.json, but the window only takes the new
                // size the next time it is placed — so this pushes the current
                // settings at the drawer that is already open.
                text: "Apply size"
                hasCursor: root.cursorActive
                bordered: true
                enabled: !drawer.busy && drawer.running
                foreground: root.foreground
                fontFamily: root.fontFamily
                fontSize: Style.font.bodySmall
                onClicked: drawer.show()
              }
            }

            Text {
              textFormat: Text.PlainText
              width: parent.width
              // Reads the shortcut rather than naming it, so the sentence cannot
              // go stale the moment the shortcut is changed.
              text: root.shortcutHint()
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }
          }

          // ---------- Geometry + refresh ----------
          PanelSeparator {
            foreground: root.foreground
          }

          Column {
            width: parent.width
            spacing: Style.space(10)

            PanelSectionHeader {
              width: parent.width
              text: "SIZE"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            SliderRow {
              width: parent.width
              label: "Width"
              display: root.percentLabel(root.setting("drawerWidthPct", 44))
              bar: button
              value: Number(root.setting("drawerWidthPct", 44))
              minimum: 10
              maximum: 100
              step: 1
              onReleased: function(v) { root.persist("drawerWidthPct", v) }
            }

            SliderRow {
              width: parent.width
              label: "Height"
              display: root.percentLabel(root.setting("drawerHeightPct", 50))
              bar: button
              value: Number(root.setting("drawerHeightPct", 50))
              minimum: 10
              maximum: 100
              step: 1
              onReleased: function(v) { root.persist("drawerHeightPct", v) }
            }

            SliderRow {
              width: parent.width
              label: "Usage refresh"
              display: root.secondsLabel(root.setting("refreshIntervalSec", 300))
              bar: button
              value: Number(root.setting("refreshIntervalSec", 300))
              minimum: 30
              maximum: 3600
              step: 30
              integer: true
              onReleased: function(v) { root.persist("refreshIntervalSec", v) }
            }

            PanelSectionHeader {
              width: parent.width
              topPadding: Style.space(4)
              text: "SHORTCUT"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            ShortcutRow {
              width: parent.width
              recording: root.recordingKey
              display: root.shortcutLabel()
              status: root.recordingKey ? "Esc to cancel" : root.keyStatus
              onArmed: root.armShortcut()
              onCleared: root.applyShortcut("")
              onReset: root.applyShortcut(root.defaultToggleKey)
            }
          }

          Text {
            textFormat: Text.PlainText
            visible: text !== ""
            width: parent.width
            topPadding: Style.space(2)
            text: root.footerText()
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
          }
        }
      }
    }
  }

  // Two big numbers side by side. The label sits above so the pair reads as a
  // header row rather than as two unrelated figures.
  component StatTile: Column {
    id: tile
    property string label: ""
    property string value: ""
    property string detail: ""
    property color foreground: Color.foreground
    property string fontFamily: Style.font.family

    spacing: Style.space(2)

    Rectangle {
      width: parent.width
      height: Math.max(Style.space(2), Style.spacing.hairline * 2)
      radius: height / 2
      color: root.alpha(tile.foreground, 0.25)
    }

    Text {
      textFormat: Text.PlainText
      text: tile.label
      color: root.dim
      font.family: tile.fontFamily
      font.pixelSize: Style.font.caption
    }

    Text {
      textFormat: Text.PlainText
      text: tile.value
      color: tile.foreground
      font.family: tile.fontFamily
      font.pixelSize: Style.font.title
      font.bold: true
    }

    Text {
      textFormat: Text.PlainText
      visible: text !== ""
      text: tile.detail
      color: root.dim
      font.family: tile.fontFamily
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
    }
  }

  component DayRow: Item {
    id: dayRow
    property var day: null
    property real ratio: 0
    property bool today: false

    implicitHeight: Math.max(dayLabel.implicitHeight, dayValue.implicitHeight) + Style.spacing.sm

    Text {
      id: dayLabel
      textFormat: Text.PlainText
      text: root.dayLabel(dayRow.day)
      color: dayRow.today ? root.foreground : root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: dayRow.today
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(52)
    }

    Rectangle {
      id: dayTrack
      anchors.left: dayLabel.right
      anchors.right: dayValue.left
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      height: Math.max(Style.space(4), Math.round(Style.spacing.controlHeight * 0.14))
      radius: height / 2
      color: root.track

      Rectangle {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        height: parent.height
        radius: parent.radius
        width: parent.width * root.clamp(dayRow.ratio, 0, 1)
        color: dayRow.today ? root.foreground : root.alpha(root.foreground, 0.55)

        Behavior on width {
          NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
        }
      }
    }

    Text {
      id: dayValue
      textFormat: Text.PlainText
      text: usage.formatTokenCount(dayRow.day ? Number(dayRow.day.tokens || 0) : 0)
      color: dayRow.today ? root.foreground : root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: true
      horizontalAlignment: Text.AlignRight
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(56)
    }

    MouseArea {
      id: dayHover
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.NoButton
    }

    PanelToolTip {
      visible: dayHover.containsMouse
      text: root.dayTooltip(dayRow.day)
      fontFamily: root.fontFamily
    }
  }

  component ModelRow: Item {
    id: modelRow
    property var row: null
    property real share: 0

    implicitHeight: modelName.implicitHeight + Style.spacing.lg

    Rectangle {
      anchors.fill: parent
      radius: Style.cornerRadius
      color: root.alpha(root.foreground, 0.05)
    }

    Rectangle {
      anchors.left: parent.left
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      width: parent.width * root.clamp(modelRow.share, 0, 1)
      radius: Style.cornerRadius
      color: root.alpha(root.foreground, 0.14)

      Behavior on width {
        NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
      }
    }

    Text {
      id: modelName
      textFormat: Text.PlainText
      text: root.modelName(modelRow.row)
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
      anchors.left: parent.left
      anchors.leftMargin: Style.space(8)
      anchors.right: modelTokens.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
    }

    Text {
      id: modelTokens
      textFormat: Text.PlainText
      text: usage.formatTokenCount(modelRow.row ? Number(modelRow.row.tokens || 0) : 0)
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      font.bold: true
      anchors.right: parent.right
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
    }

    MouseArea {
      id: modelHover
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.NoButton
    }

    PanelToolTip {
      visible: modelHover.containsMouse
      text: root.modelTooltip(modelRow.row)
      fontFamily: root.fontFamily
    }
  }

  // One limit window: label, a spent-fraction meter in the day chart's
  // shapes, and the percent with the time left until it resets. The colours
  // are the window's tier — green under 35%, yellow through 85%, red above —
  // so a filling window announces itself before it stops the next prompt.
  // The exact percent and the absolute reset time ride the tooltip.
  component LimitRow: Item {
    id: limitRow
    property var window: null
    readonly property real percent: root.clamp(window ? Number(window.percent) : 0, 0, 1)
    readonly property color tierColor: root.limitTierColor(limitRow.percent)
    readonly property bool red: root.limitTier(limitRow.percent) === "red"

    implicitHeight: Math.max(limitLabel.implicitHeight, limitValue.implicitHeight) + Style.spacing.sm

    Text {
      id: limitLabel
      textFormat: Text.PlainText
      text: limitRow.window ? String(limitRow.window.label || "") : ""
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(84)
    }

    Rectangle {
      id: limitTrack
      anchors.left: limitLabel.right
      anchors.right: limitValue.left
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      height: Math.max(Style.space(4), Math.round(Style.spacing.controlHeight * 0.14))
      radius: height / 2
      color: root.track

      Rectangle {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        height: parent.height
        radius: parent.radius
        width: parent.width * limitRow.percent
        color: limitRow.tierColor

        Behavior on width {
          NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic }
        }
      }
    }

    // Sized to the widest value ("100% · 31d 1h") so every meter ends in the
    // same place.
    TextMetrics {
      id: limitValueMetrics
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      text: "100% · 31d 1h"
    }

    Text {
      id: limitValue
      textFormat: Text.PlainText
      text: {
        if (!limitRow.window) return ""
        var pct = Math.round(Number(limitRow.window.percent) * 100)
        var reset = root.limitResetText(Number(limitRow.window.resetMs))
        return reset !== "" ? pct + "% · " + reset : pct + "%"
      }
      color: limitRow.tierColor
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: limitRow.red
      horizontalAlignment: Text.AlignRight
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      width: Math.ceil(limitValueMetrics.advanceWidth)
    }

    MouseArea {
      id: limitHover
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.NoButton
    }

    PanelToolTip {
      visible: limitHover.containsMouse
      text: root.limitTooltip(limitRow.window)
      fontFamily: root.fontFamily
    }
  }

  // PanelSlider with the label and the resolved value above it. `value` is
  // bound from settings, so the knob jumps as the drag commits.
  component SliderRow: Column {
    id: sliderRow
    property string label: ""
    property string display: ""
    property var bar: null
    property real value: 0
    property real minimum: 0
    property real maximum: 1
    property real step: 1
    property bool integer: false

    signal released(real value)

    spacing: Style.space(2)

    Item {
      width: parent.width
      implicitHeight: Math.max(sliderLabel.implicitHeight, sliderDisplay.implicitHeight)

      Text {
        id: sliderLabel
        textFormat: Text.PlainText
        text: sliderRow.label
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        id: sliderDisplay
        textFormat: Text.PlainText
        text: sliderRow.display
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        horizontalAlignment: Text.AlignRight
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    PanelSlider {
      id: slider
      width: parent.width
      bar: sliderRow.bar
      value: sliderRow.value
      minimum: sliderRow.minimum
      maximum: sliderRow.maximum
      step: sliderRow.step
      integer: sliderRow.integer
      onReleased: function(v) { sliderRow.released(v) }
    }
  }

  // The shortcut row reads as a setting rather than a button: the label says
  // what it is, the value on the right says what it currently is, and the whole
  // row is the click target. While it is armed the value turns into an
  // instruction instead, because the user is about to press something and needs
  // to know the panel is listening.
  component ShortcutRow: Column {
    id: shortcutRow
    property bool recording: false
    property string display: ""
    property string status: ""
    property bool statusIsError: false

    signal armed()
    signal cleared()
    signal reset()


    spacing: Style.space(2)

    Item {
      id: shortcutRowItem
      width: parent.width
      implicitHeight: Math.max(shortcutLabel.implicitHeight, shortcutValue.implicitHeight)

      // Declared before the label and the actions on purpose. Siblings take
      // input in declaration order, so a full-row MouseArea placed after them
      // sits on top and swallows every click meant for Off and Default — which
      // would leave the row impossible to arm as well as impossible to change.
      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: shortcutRow.armed()
      }

      Text {
        id: shortcutLabel
        textFormat: Text.PlainText
        text: "Toggle shortcut"
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
      }

      Row {
        spacing: Style.space(6)
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter

        Text {
          id: shortcutValue
          textFormat: Text.PlainText
          text: shortcutRow.recording ? "Press keys…" : shortcutRow.display
          color: shortcutRow.recording ? root.foreground : root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          anchors.verticalCenter: parent.verticalCenter
        }

        CaptionAction {
          visible: !shortcutRow.recording && shortcutRow.display !== ""
          text: "Off"
          foreground: root.dim
          fontFamily: root.fontFamily
          onClicked: shortcutRow.cleared()
        }

        CaptionAction {
          visible: !shortcutRow.recording
          text: "Default"
          foreground: root.dim
          fontFamily: root.fontFamily
          onClicked: shortcutRow.reset()
        }
      }
    }

    Text {
      textFormat: Text.PlainText
      visible: text !== ""
      width: parent.width
      text: shortcutRow.status
      color: shortcutRow.statusIsError ? root.urgent : root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      horizontalAlignment: Text.AlignRight
      elide: Text.ElideRight
    }
  }

  // A caption-sized text button, for the handful of row-level actions the
  // panel needs. Kept here rather than pulled in so it inherits the panel's
  // colours and font the way the rest of the rows do.
  component CaptionAction: Item {
    id: action
    property string text: ""
    property color foreground: Color.foreground
    property string fontFamily: Style.font.family

    signal clicked()

    implicitWidth: actionLabel.implicitWidth + Style.space(8)
    implicitHeight: Math.max(actionLabel.implicitHeight, Style.space(14))

    Text {
      id: actionLabel
      textFormat: Text.PlainText
      text: action.text
      color: action.foreground
      font.family: action.fontFamily
      font.pixelSize: Style.font.caption
      anchors.centerIn: parent
    }

    Rectangle {
      anchors.fill: parent
      anchors.margins: -Style.space(2)
      radius: Style.cornerRadius
      color: Style.selectedFillFor(action.foreground, Color.accent)
      opacity: actionMouse.containsPress ? 0.5 : (actionMouse.containsMouse ? 0.25 : 0)
      Behavior on opacity { NumberAnimation { duration: 100 } }
    }

    MouseArea {
      id: actionMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: action.clicked()
    }
  }
}