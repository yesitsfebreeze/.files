-- .files on Omarchy. Loaded by the one require line hooks/install-omarchy.sh
-- adds to bindings.lua; that file stays yours.

-- WezTerm is a terminal like Omarchy's own, whose rules only know "wezterm":
-- the tag is what Super+C/V look for.
o.window("org\\.wezfurlong\\.wezterm", { tag = "+terminal" })

-- The cockpit is a screen of its own, apart from the desktop: a special
-- workspace that holds WezTerm, fullscreen, and nothing else. Swipe up with
-- three fingers, Super+F5 or the tmux key goes there; swipe down, or the same
-- key, goes back. Swipe up was Omarchy's agent console, which stays on Super+` .
local COCKPIT = "special:cockpit"
local WEZTERM = "org.wezfurlong.wezterm"
local TOGGLE = hl.dsp.workspace.toggle_special("cockpit")

hl.workspace_rule({ workspace = COCKPIT, gaps_in = 0, gaps_out = 0, no_border = true, no_rounding = true })
o.window("org\\.wezfurlong\\.wezterm", { workspace = COCKPIT .. " silent", fullscreen = true })
o.bind("SUPER + F5", "Cockpit", TOGGLE)
o.rebind("SUPER + ALT + RETURN", "Cockpit", TOGGLE)

-- The machine overview is the cockpit's mirror image: btop, heaviest programs
-- first, in a WezTerm of its own. Swipe down goes there, swipe up goes back.
-- Swipe down was the Omarchy menu, which stays on Super+Space.
local MACHINE = "special:machine"
local BTOP = "org.omarchy.machine"
hl.workspace_rule({ workspace = MACHINE, gaps_in = 0, gaps_out = 0, no_border = true, no_rounding = true })
o.window("org\\.omarchy\\.machine", { workspace = MACHINE .. " silent", fullscreen = true })

-- A swipe closes the screen the opposite swipe opened, and otherwise opens its
-- own; repeating a swipe does nothing. Hyprland's "special" action would follow
-- the fingers, but it toggles, so the same direction would close again.
--
-- The cockpit lies above the desktop and the overview below it. Omarchy slides
-- every special workspace in from the top and out again there, one style for
-- all, so the overview borrows the other edge for its own slide only.
local function slide(leaf, speed, edge)
  hl.animation({ leaf = leaf, enabled = true, speed = speed, bezier = "easeOutQuint", style = "slide " .. edge })
end
local function toggle(name, opening)
  local leaf, speed, usual, flipped = "specialWorkspaceOut", 2, "bottom", "top"
  if opening then leaf, speed, usual, flipped = "specialWorkspaceIn", 3, "top", "bottom" end
  if name == MACHINE then slide(leaf, speed, flipped) end
  hl.dispatch(hl.dsp.workspace.toggle_special((name:gsub("^special:", ""))))
  if name == MACHINE then slide(leaf, speed, usual) end
end
local function swipe(direction, own, opposite)
  hl.gesture({ fingers = 3, direction = direction, action = "unset" })
  hl.gesture({ fingers = 3, direction = direction, action = function()
    local open = hl.get_active_special_workspace()
    local name = open and open.name
    if name == own then return end
    local closing = name == opposite
    toggle(closing and opposite or own, not closing)
  end })
end
swipe("up", COCKPIT, MACHINE)
swipe("down", MACHINE, COCKPIT)

-- Hyprland draws fullscreen windows solid, and Omarchy's transparency setting
-- (Appearance > Windows) leaves them so. Both screens follow that setting too;
-- changing it runs this file again, and set_prop outranks its rules.
local toggles = (os.getenv("XDG_STATE_HOME") or os.getenv("HOME") .. "/.local/state") .. "/omarchy/toggles/hypr/window-"
local function set(mode) return io.open(toggles .. mode .. ".lua") ~= nil end
local glass = set("opaque") and "1" or set("glassy") and "0.75" or "0.985"
local function glaze(window)
  hl.dispatch(hl.dsp.window.set_prop({ window = "address:" .. window.address, prop = "opacity_fullscreen", value = glass }))
end
for _, screen in ipairs({ COCKPIT, MACHINE }) do
  for _, window in ipairs(hl.get_workspace_windows(screen) or {}) do glaze(window) end
end

-- Omarchy dims what is behind a special workspace. Its console needs that; the
-- glass here would only turn black.
local function ours(ws) return ws and (ws.name == COCKPIT or ws.name == MACHINE) end
local function undim(here) hl.config({ decoration = { dim_special = here and 0 or 0.6 } }) end
undim(ours(hl.get_active_special_workspace()))

-- Running from login on, and again if it was closed when you go there. (Not on
-- workspace.created: that also fires for a window just opening there, and would
-- start a second one.)
o.launch_on_start("wezterm")
hl.on("workspace.special_active", function(ws)
  undim(ours(ws))
  -- (Without arguments: btop's WezTerm has some.)
  if ws and ws.name == COCKPIT then hl.exec_cmd("pgrep -fx '.*wezterm-gui' || " .. o.launch("wezterm")) end
  -- btop starts on the first visit and then stays, so its graphs have a past.
  -- (The ^ keeps pgrep from finding the shell and terminal that run it. With
  -- --config, btop looks for themes only where --themes-dir says.)
  if ws and ws.name == MACHINE then
    hl.exec_cmd("pgrep -f '^btop --config .*machine' || " .. o.launch("wezterm start --class " .. BTOP
      .. " -- btop --config ~/.config/btop/machine.conf --themes-dir ~/.config/btop/themes"))
  end
end)

-- Whatever else opens there, such as a link's browser, belongs to the desktop:
-- it moves to the workspace underneath, and the view follows it.
hl.on("window.open", function(window)
  local ws = window and window.workspace
  if not ours(ws) then return end
  if window.class == WEZTERM or window.class == BTOP then return glaze(window) end
  local below = ws.monitor and ws.monitor.active_workspace
  if below then hl.dispatch(hl.dsp.window.move({ window = "address:" .. window.address, workspace = tostring(below.id), follow = true })) end
end)

-- A click is a physical press of the touchpad (two fingers: right, three:
-- middle); a touch alone does nothing.
hl.config({ input = { touchpad = { tap_to_click = false } } })

-- The Shard menu: agents on a chosen machine, status, start and stop.
o.bind("SUPER + H", "Shard", "omarchy-menu toggle shard")

-- The sphere: Alt and Super tapped together open the chat, and tapped again send
-- and close it. Held, they record a spoken command, sent on letting go. With a
-- third key it was another shortcut, and nothing is sent. The keys are matched
-- without their modifiers, which change between a modifier's press and release.
local both, alone = false, false
local function sphere(method) hl.exec_cmd("omarchy-shell -q sphere " .. method) end
for key, other in pairs({ Super_L = "Alt_L", Alt_L = "Super_L" }) do
  o.bind(key, "Alt + Super: tap to chat, hold to talk", function()
    if both or not hl.is_key_down(other) then return end
    both, alone = true, false
    sphere("press")
  end, { ignore_mods = true, non_consuming = true, transparent = true })
  -- Hyprland skips this one when another key was used in between, and not the next.
  o.bind(key, nil, function() alone = true end, { release = true, ignore_mods = true, non_consuming = true })
  o.bind(key, nil, function()
    if not both then return end
    both = false
    sphere(alone and "release" or "abort")
  end, { release = true, ignore_mods = true, non_consuming = true, transparent = true })
end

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
