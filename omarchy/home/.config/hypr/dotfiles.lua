-- .files on Omarchy. Loaded by the one require line hooks/install-omarchy.sh
-- adds to bindings.lua; that file stays yours.

-- WezTerm is a terminal like Omarchy's own, whose rules only know "wezterm":
-- the tag is what Super+C/V look for.
o.window("org\\.wezfurlong\\.wezterm", { tag = "+terminal" })

-- The cockpit is a screen of its own, apart from the desktop: a special
-- workspace that holds WezTerm, fullscreen, and nothing else. Swipe up with
-- three fingers, Super+F5 or the tmux key goes there, and the same goes back.
-- Swipe up was Omarchy's agent console, which stays on Super+` .
local COCKPIT = "special:cockpit"
local WEZTERM = "org.wezfurlong.wezterm"
local TOGGLE = hl.dsp.workspace.toggle_special("cockpit")

hl.workspace_rule({ workspace = COCKPIT, gaps_in = 0, gaps_out = 0, no_border = true, no_rounding = true })
o.window("org\\.wezfurlong\\.wezterm", { workspace = COCKPIT .. " silent", fullscreen = true })
o.bind("SUPER + F5", "Cockpit", TOGGLE)
o.rebind("SUPER + ALT + RETURN", "Cockpit", TOGGLE)
hl.gesture({ fingers = 3, direction = "up", action = "unset" })
hl.gesture({ fingers = 3, direction = "up", action = "special", workspace_name = "cockpit" })

-- Hyprland draws fullscreen windows solid, and Omarchy's transparency setting
-- (Appearance > Windows) leaves them so. The cockpit follows that setting too;
-- changing it runs this file again, and set_prop outranks its rules.
local toggles = (os.getenv("XDG_STATE_HOME") or os.getenv("HOME") .. "/.local/state") .. "/omarchy/toggles/hypr/window-"
local function set(mode) return io.open(toggles .. mode .. ".lua") ~= nil end
local glass = set("opaque") and "1" or set("glassy") and "0.75" or "0.985"
local function glaze(window)
  hl.dispatch(hl.dsp.window.set_prop({ window = "address:" .. window.address, prop = "opacity_fullscreen", value = glass }))
end
for _, window in ipairs(hl.get_workspace_windows(COCKPIT) or {}) do glaze(window) end

-- Omarchy dims what is behind a special workspace. Its console needs that; the
-- glass here would only turn black.
local function undim(cockpit) hl.config({ decoration = { dim_special = cockpit and 0 or 0.6 } }) end
local now = hl.get_workspace(COCKPIT)
undim(now and now.visible)

-- Running from login on, and again if it was closed when you go there. (Not on
-- workspace.created: that also fires for a window just opening there, and would
-- start a second one.)
o.launch_on_start("wezterm")
hl.on("workspace.special_active", function(ws)
  local here = ws and ws.name == COCKPIT
  undim(here)
  if here then hl.exec_cmd("pgrep -x wezterm-gui || " .. o.launch("wezterm")) end
end)

-- Whatever else opens there, such as a link's browser, belongs to the desktop:
-- it moves to the workspace underneath, and the view follows it.
hl.on("window.open", function(window)
  local ws = window and window.workspace
  if not ws or ws.name ~= COCKPIT then return end
  if window.class == WEZTERM then return glaze(window) end
  local below = ws.monitor and ws.monitor.active_workspace
  if below then hl.dispatch(hl.dsp.window.move({ window = "address:" .. window.address, workspace = tostring(below.id), follow = true })) end
end)

-- The Shard menu: agents on a chosen machine, status, start and stop.
o.bind("SUPER + H", "Shard", "omarchy-menu toggle shard")

-- Windows: no border, slightly round corners, and the smallest gaps that make a
-- tiled terminal a whole number of cells, so no strip is left inside it.
-- For 1920x1080 at scale 1, the 26 px bar and a 9x18 cell (Departure Mono 10.5):
--   height 1080 - 26 = 58 * 18 + 10      -> 5 above, 5 below
--   width  1920      = 213 * 9 + 3       -> 1 left, 2 right
--   halves 960 - 1 - 5 = 960 - 2 - 4 = 106 * 9: one column (9 px) between them
-- Another screen, bar or font size needs these sums again. Stacked windows
-- cannot fit exactly (58 rows leave no row for the gap); split in tmux instead.
hl.config({
  general = {
    border_size = 0,
    gaps_out = { top = 5, right = 2, bottom = 5, left = 1 },
    gaps_in = { top = 2, right = 5, bottom = 2, left = 4 },
  },
  decoration = { rounding = 5 },
})
