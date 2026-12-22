# Agent Drawer

An [Omarchy](https://omarchy.org) plugin that runs your default coding agent — or
[Herdr](https://herdr.dev) — in a floating drawer under the menubar, with a panel
for its size, usage, and toggle shortcut.

The drawer is a real terminal window, so the agent session stays alive between
shows. Hiding parks it out of sight rather than killing it — you can slide back
in and pick up the same conversation.

Herdr runs in the drawer as a client of its own background server, so its panes
and agents keep working whether the drawer is showing, hidden, or closed
entirely.

## Features

- **Runs your default agent or Herdr.** Pick one in the panel; Herdr attaches to
  the persistent session you already use, so the drawer becomes a view you can
  open and dismiss without disturbing the work.
- **Floats over everything, fullscreen included.** The drawer slides in above
  all windows on whichever workspace you are on — including maximized and
  true-fullscreen ones. It works by being pinned: on a scrolling workspace a
  maximized or fullscreen window paints over every floating window on it, and
  a pinned window is Hyprland's one sanctioned exception, rendering above
  both and taking input there. Your windows are never demoted, restored, or
  otherwise touched — the drawer simply floats over them. One side effect of
  the pin: while it is shown it is visible on every workspace, not just the
  one it was opened on. The pin is set by a window rule in
  `~/.config/hypr/hyprland.lua` —
  `o.window("org\\.omarchy\\.agent-drawer", { pin = true, float = true })` —
  which also floats the window at map, since pin only takes on floating
  windows; the script re-pins on show as a fallback for setups without the
  rule.
- **Follows the pointer out.** Move the cursor out of the drawer and it hides
  after a short grace (800 ms, `AGENT_DRAWER_DISMISS_GRACE`); bringing the
  cursor back inside cancels it, any time. The check watches the pointer
  itself rather than focus events — a pinned window keeps focus when the
  cursor crosses onto a gap or the bar, where no window takes focus, so
  waiting for a focus edge would leave a drawer that never dismisses.
  Losing focus another way — the keyboard, a workspace switch — arms the
  same grace.
- **Stays alive when hidden.** Hiding moves the window to an inactive special
  workspace instead of closing it, so long-running agent sessions survive.
- **Percentage sizing.** Width and height are percentages of the focused
  monitor, so the same setting looks right on any display.
- **Token usage.** Daily and weekly token counts, broken down by model. OpenCode
  is read from its local database; other agents use Omarchy's shared usage
  records when available.
- **Limit windows.** How full the 5-hour, weekly and monthly windows are, with
  reset times — flip the panel between Usage and Limits, or right-click the
  bar count. Pick which window the bar count shows, or leave it on the
  fullest.
- **Configurable shortcut.** Set the toggle combo in the panel; the binding is
  written to a clearly marked region of your Hyprland config so it survives
  reloads.

## Requirements

- Omarchy (Hyprland)
- `omarchy-agent` — launches your configured default agent, unless you choose
  Herdr
- `herdr` — only needed when the drawer is set to launch Herdr
- `python3`, `jq`, `hyprctl`

## Install

Clone into your Omarchy plugins directory and restart the shell:

```sh
git clone https://github.com/solomonmay/agent-drawer \
  ~/.config/omarchy/plugins/agent-drawer
omarchy-restart-shell
```

Then add the bar widget:

```sh
omarchy bar put agent-drawer
```

The widget is live immediately — no shell restart is needed after that.

### Omarchy 4.6+ (hyprbars titlebars)

Starting with Omarchy 4.6, floating windows get a hyprbars titlebar by default.
That titlebar replaces the drawer’s top border. To keep the drawer rendering
correctly, add this rule to `~/.config/hypr/hyprland.lua` (next to your other
`o.window(...)` rules):

```lua
-- Opt the agent drawer out of Omarchy hyprbars so its top border renders.
hl.window_rule({
  match = { class = "org.omarchy.agent-drawer" },
  ["hyprbars:no_bar"] = true,
})
```

Reload Hyprland config after saving (`hyprctl reload`). This only affects the
agent drawer window.

## Usage

| Action | Result |
| --- | --- |
| Left click the bar button | Open the settings and usage panel |
| Right click the bar icon | Slide the drawer in or out |
| Right click the count beside it | Flip the readout between tokens and limits |
| Middle click | Restart the drawer |

The drawer also has a command of its own. It lives in the plugin's `bin/`
directory, which is not on your `PATH`, so call it by full path — or add the
directory yourself:

```sh
export PATH="$HOME/.config/omarchy/plugins/agent-drawer/bin:$PATH"
```

```sh
agent-drawer show      # slide in
agent-drawer hide      # park it, agent keeps running
agent-drawer toggle    # whichever is opposite
agent-drawer restart   # relaunch the agent (or reattach Herdr)
agent-drawer status    # visible | hidden
agent-drawer target    # agent | herdr — what the next launch will run
```

## Settings

All settings live in the panel, under the bar button's left click.

| Setting | Default | Notes |
| --- | --- | --- |
| Launch | `Default agent` | `Default agent` or `Herdr`. Applies on Restart or the next launch |
| Stats view | `Usage` | `Usage` or `Limits`; also flipped by right-clicking the bar count |
| Bar shows | `auto` | Which limit window the bar count shows; also pickable in the limits view |
| Usage refresh interval | `300`s | How often token counts are re-read |
| Drawer width | `44`% | Of the focused monitor |
| Drawer height | `50`% | Of the focused monitor |
| Toggle shortcut | `SUPER + SHIFT + A` | Empty switches it off |

Sizes are percentages rather than pixels so one setting works across displays
with different resolutions. Values are clamped to `10..100`.

`SUPER + SHIFT + A` collides with an existing Omarchy binding by default. The
plugin takes it over — that is the intent, but it means the shortcut stops
opening whatever used to own it.

### Herdr

Set **Launch** to `Herdr` and the drawer runs `herdr` instead of
`omarchy-agent`. That attaches to your persistent Herdr session, starting its
server if it is not already running, so the drawer shows the workspaces, tabs,
and panes you already have.

Unlike the default agent, the session does not depend on the drawer's window:
Restart, hiding, or closing the drawer only detaches the client. Agents inside
Herdr keep working, and the next attach picks up where they are. The drawer's
Herdr client mirrors the same session as any other Herdr client you have open.

If `herdr` is not on `PATH`, the drawer logs that and falls back to the default
agent rather than failing to open.

## Environment variables

Settings changed through the panel are the normal way to configure this. The
environment variables below are useful for testing, or for scripting something
around the drawer.

| Variable | Purpose |
| --- | --- |
| `AGENT_DRAWER_LAUNCHER` | What to launch: `agent` or `herdr`, overriding the setting |
| `AGENT_DRAWER_WIDTH_PCT` | Width as a percentage, overriding the setting |
| `AGENT_DRAWER_HEIGHT_PCT` | Height as a percentage, overriding the setting |
| `AGENT_DRAWER_GAP` | Pixels between the drawer and the screen edges (default `8`) |
| `AGENT_DRAWER_OPEN_MS` | Slide-in duration (default `280`) |
| `AGENT_DRAWER_CLOSE_MS` | Slide-out duration (default `220`) |
| `AGENT_DRAWER_LAUNCH_TIMEOUT` | Seconds to wait for the agent to appear (default `8`) |
| `AGENT_DRAWER_OFFSCREEN_PAD` | How far off-screen the drawer parks (default `24`) |

## How the shortcut is stored

Omarchy has no first-class way for a plugin to declare a keybinding, so the
binding is written to a marked region at the end of
`~/.config/hypr/bindings.lua`:

```lua
-- agent-drawer-bind-start
-- Generated by the Agent Drawer panel. Edits inside this region are
-- replaced the next time the shortcut is changed.
hl.unbind("SUPER + SHIFT + A")
o.bind("SUPER + SHIFT + A", "Agent Drawer", "omarchy-shell -q agent-drawer drawerToggle")
-- agent-drawer-bind-end
```

Everything between the markers is regenerated whenever you change the shortcut,
so treat it as generated. Each change is applied with `hyprctl reload`, and the
previous combo is unbound first — Hyprland keeps bindings that a reload no
longer mentions, so without that the old shortcut would keep working.

Changing the shortcut takes over the new combo from whatever else owned it. If
something important stops working afterwards, that is usually why.

## How usage is read

For OpenCode, token counts come from OpenCode's local SQLite database, so they
cost nothing extra and reflect real usage. The count includes cache reads,
which dominate a typical day's total.

The 5-hour, weekly, and monthly limit windows come from Omarchy's shared usage
record (`~/.local/state/omarchy/agents/usage/opencode.json`) — the same
windows Omarchy's own agents panel shows — merged onto the database's token
counts, so the drawer and the agents panel always agree.

For any other default agent, the drawer reads that shared record wholesale
(`~/.local/state/omarchy/agents/usage/<agent>.json`). Agents with no Omarchy
usage collector still open in the drawer, but the panel will show no usage
data until Omarchy records it.

## Troubleshooting

**The bar button is missing.** `omarchy bar put agent-drawer`.

**The drawer does not appear.** `agent-drawer status` reports `visible` or
`hidden`; if `hidden`, the window may still be launching — `agent-drawer
restart` and watch the journal.
**The drawer opens the wrong thing.** `agent-drawer target` prints what the next
launch will run. Check **Launch** in the panel, and make sure
`AGENT_DRAWER_LAUNCHER` is not set in the environment the shell inherited.
**Nothing happens on the shortcut.** Check it is actually bound:

```sh
hyprctl binds -j | jq '.[] | select(.description == "Agent Drawer")'
```

**Plugin errors.**

```sh
journalctl --user --since '5 min ago' | grep -i agent-drawer
```

## License

MIT — see [LICENSE](LICENSE).
