local wezterm = require("wezterm")
local config = wezterm.config_builder()
local act = wezterm.action

local home = os.getenv("HOME") or ""
local default_font = "CaskaydiaCove Nerd Font"

-- Windows runs the cockpit natively (Nu in tmux) where its launcher is installed.
-- Without it Windows is only the window: everything else runs in WSL. `home` becomes the WSL
-- home as Windows reads it, and host() maps a WSL path the same way. Asked once
-- per process (one wsl.exe) and kept in wezterm.GLOBAL.
local is_windows = wezterm.target_triple:find("windows") ~= nil
-- Linux means Omarchy: Hyprland tiles the window and owns Super.
local is_linux = wezterm.target_triple:find("linux") ~= nil
local wsl_root = ""
local function host(p)
	-- Native: the scripts write Git sh's /c/… .
	p = is_windows and wsl_root == "" and p:gsub("^/(%a)/", "%1:/") or p
	return (is_windows and p:sub(1, 1) == "/") and wsl_root .. p or p
end
local launcher = (os.getenv("LOCALAPPDATA") or "") .. "\\Programs\\dotfiles-windows\\home\\.local\\bin\\tmux-windows.cmd"
local found = is_windows and io.open(launcher)
local is_native = found and found:close() or false
if is_native then
	home = (os.getenv("USERPROFILE") or ""):gsub("\\", "/")
	config.default_prog = { "cmd.exe", "/c", launcher }
elseif is_windows then
	if not wezterm.GLOBAL.wsl then
		local ok, out = wezterm.run_child_process({ "wsl.exe", "-e", "sh", "-c", 'printf "%s %s" "$WSL_DISTRO_NAME" "$HOME"' })
		wezterm.GLOBAL.wsl = ok and out or ""
	end
	local distro, wsl_home = wezterm.GLOBAL.wsl:match("^(%S+) (/%S*)$")
	if distro then
		wsl_root = "//wsl.localhost/" .. distro
		home = wsl_root .. wsl_home
		-- ~/.local/bin first: the tmux fork, not the stock one.
		config.default_prog = {
			"wsl.exe", "-d", distro, "--cd", "~", "-e", "sh", "-c",
			'PATH="$HOME/.local/bin:$HOME/.cargo/bin:/home/linuxbrew/.linuxbrew/bin:/home/linuxbrew/.linuxbrew/sbin:$PATH" exec "$HOME/.local/bin/tmux-main"',
		}
	end
else
	config.default_prog = { home .. "/.local/bin/tmux-main" }
	config.set_environment_variables = {
		XDG_CONFIG_HOME = home .. "/.config",
		-- ~/.local/bin first: the tmux fork, not the stock one.
		PATH = home .. "/.local/bin:" .. home .. "/.cargo/bin:/opt/homebrew/bin:/opt/homebrew/sbin:" .. (os.getenv(
			"PATH"
		) or ""),
	}
end

config.color_scheme = "Gruvbox Material (Gogh)"
config.enable_tab_bar = false

-- The F5 s c font pick and its live preview. manual → internals/wezterm, "Font".
local font_file = home .. "/.local/state/wezterm/font.txt"
wezterm.add_to_config_reload_watch_list(font_file)
local picked = io.open(font_file)
local family = picked and picked:read("l") or ""
if picked then
	picked:close()
end
-- The F5 cockpit's `wezterm` group (cockpit.json) names one of these actions.
local cockpit = {
	bigger = act.IncreaseFontSize,
	smaller = act.DecreaseFontSize,
	reset = act.ResetFontSize,
	close = act.CloseCurrentTab({ confirm = false }),
}
-- The wallpaper tint. theme.sh sends base00 as the `bg` user var; it becomes a
-- window override (a config reload takes ~700 ms), rebuilt when bg_key changes.
-- `tinted` is nil while no image is on. Locked (tmux-lock's `lock` var), the only
-- layer is the unblurred image.
local tinted, bg_key, seed_bg
local function retint(window)
	local o = window:get_config_overrides() or {}
	local locked = wezterm.GLOBAL.locked
	local id, want = tostring(window:window_id()), tinted and bg_key .. (wezterm.GLOBAL.bg or "") .. (locked and " locked" or "")
	local got = wezterm.GLOBAL.tinted or {}
	if got[id] == want and (want or not o.background) then
		return
	end
	got[id] = want
	wezterm.GLOBAL.tinted = got
	o.background = want and tinted(wezterm.GLOBAL.bg or seed_bg, locked) or nil
	window:set_config_overrides(o)
end
wezterm.on("window-config-reloaded", retint)
wezterm.on("user-var-changed", function(window, pane, name, value)
	if name == "wez" and cockpit[value] then
		return window:perform_action(cockpit[value], pane)
	end
	if name == "bg" then
		wezterm.GLOBAL.bg = value
		return retint(window)
	end
	if name == "lock" then
		wezterm.GLOBAL.locked = value == "1" or nil
		return retint(window)
	end
	if name ~= "font" then
		return
	end
	local o = window:get_config_overrides() or {}
	o.font = value ~= "" and wezterm.font_with_fallback({ value, default_font, "Menlo" }) or nil
	window:set_config_overrides(o)
end)

config.font = wezterm.font_with_fallback({
	family ~= "" and family or default_font,
	"CaskaydiaCove Nerd Font",
	"CaskaydiaCove NF",
	"JetBrainsMono Nerd Font",
	"Cascadia Code",
	"Menlo",
})
-- A point is 1/72 inch on macOS and 1/96 elsewhere: 10.5 is 14 there.
config.font_size = is_linux and 10.5 or 14.0
config.line_height = 1.0
config.font_dirs = { home .. "/Library/Fonts" }

-- Non-native fullscreen: a display change can shove the frame half off-screen, so
-- every resize re-fills a window whose width matches no screen (throttled 2 s),
-- unless Alt+Enter took it out. Width only: macOS may push the frame below the
-- notch without resizing it. manual → internals/wezterm.
config.native_macos_fullscreen_mode = false
config.macos_fullscreen_extend_behind_notch = true
local function fill(window)
	if (wezterm.GLOBAL.windowed or {})[tostring(window:window_id())] then
		return
	end
	local d = window:get_dimensions()
	if not d.is_full_screen then
		return window:toggle_fullscreen()
	end
	for _, s in pairs(wezterm.gui.screens().by_name) do
		if s.width == d.pixel_width then
			return
		end
	end
	local refit = wezterm.GLOBAL.refit or {}
	local id, now = tostring(window:window_id()), os.time()
	if now - (refit[id] or 0) < 2 then
		return
	end
	refit[id] = now
	wezterm.GLOBAL.refit = refit
	window:toggle_fullscreen()
end
if not is_linux then
	wezterm.on("window-config-reloaded", fill)
	wezterm.on("window-resized", fill)
end

-- An opaque macOS window gets a shadow and a light 1 px frame line; drop both.
config.window_decorations = is_linux and "NONE" or "RESIZE|MACOS_FORCE_DISABLE_SHADOW"
config.default_cursor_style = "BlinkingBlock"
-- The image `wezterm-bg` renders. manual → internals/wezterm, "Background".
local bg_dir = home .. "/.local/state/wezterm/"
wezterm.add_to_config_reload_watch_list(bg_dir .. "background.txt")
wezterm.add_to_config_reload_watch_list(bg_dir .. "background")
local bg_state = io.open(bg_dir .. "background.txt")
local bg_img = io.open(bg_dir .. "background")
if bg_state and bg_img then
	-- Watched too: a replaced source is rendered again, only when it is the newer.
	local src = bg_state:read("l")
	bg_key = (src or "") .. " " .. (bg_state:read("a") or "") .. " "
	bg_state:seek("set")
	bg_state:read("l")
	wezterm.add_to_config_reload_watch_list(host(src or ""))
	-- WezTerm's own env lacks magick, so hand it the panes' PATH.
	local render = { "sh", "-c", '[ "$1" -nt "$2" ] && exec wezterm-bg "$1"', "_", src or "", (bg_dir .. "background"):sub(#wsl_root + 1) }
	if is_native then
		render[1] = "C:/Program Files/Git/usr/bin/sh.exe"
		render[3] = 'PATH="$HOME/.local/bin:$HOME/AppData/Local/Programs/ImageMagick:/usr/bin:$PATH"; ' .. render[3]
		wezterm.background_child_process(render)
	elseif is_windows then
		render[3] = 'PATH="$HOME/.local/bin:$PATH"; ' .. render[3]
		wezterm.background_child_process({ "wsl.exe", "-e", table.unpack(render) })
	else
		wezterm.background_child_process({ "env", "PATH=" .. config.set_environment_variables.PATH, table.unpack(render) })
	end
	bg_state:read("l")
	local dark = tonumber(bg_state:read("l")) or 60
	local tint = math.min(tonumber(bg_state:read("l")) or 0, 100)
	config.background = {
		{
			source = { File = bg_dir .. "background" },
			width = "Cover",
			height = "Cover",
			horizontal_align = "Center",
			vertical_align = "Middle",
			repeat_x = "NoRepeat",
			repeat_y = "NoRepeat",
			-- Every 20 halves it, so it nears black but never gets there.
			hsb = { brightness = 0.5 ^ (dark / 20) },
		},
	}
	-- Tint: base00 over the image at tint %. theme-bg seeds new windows.
	local image = config.background[1]
	-- Until wezterm-bg has rendered the lock image, the source stands in.
	local lf = io.open(bg_dir .. "background.lock")
	local sharp = { source = { File = lf and bg_dir .. "background.lock" or host(src or "") }, width = "Cover", height = "Cover", horizontal_align = "Center", vertical_align = "Middle", repeat_x = "NoRepeat", repeat_y = "NoRepeat" }
	if lf then
		lf:close()
	end
	tinted = function(base00, locked)
		if locked then
			return { sharp }
		end
		if not (base00 and base00:match("^#%x%x%x%x%x%x$")) or tint <= 0 then
			return { image }
		end
		return { image, { source = { Color = base00 }, width = "100%", height = "100%", opacity = tint / 100 } }
	end
	wezterm.add_to_config_reload_watch_list(bg_dir .. "theme-bg")
	local tf = io.open(bg_dir .. "theme-bg")
	seed_bg = tf and tf:read("l")
	config.background = tinted(seed_bg)
	if tf then
		tf:close()
	end
end
if bg_state then
	bg_state:close()
end
if bg_img then
	bg_img:close()
end
config.audible_bell = "Disabled"
-- The grid is anchored top-left, so it never shifts on resize.
config.window_padding = { left = 0, right = 0, top = 0, bottom = 0 }
-- Tiled, the height is rarely whole rows: the bar stays on the bottom edge.
if is_linux then
	config.window_content_alignment = { horizontal = "Left", vertical = "Bottom" }
end
config.adjust_window_size_when_changing_font_size = false
config.front_end = "WebGpu"
config.max_fps = 60
config.animation_fps = 60
config.enable_kitty_keyboard = false
config.disable_default_key_bindings = true

local paste = act.PasteFrom("Clipboard")
if is_native then
	local probe = home .. "/.local/bin/clipboard-image.exe"
	local text_paste = paste
	paste = wezterm.action_callback(function(window, pane)
		-- Claude and Codex read images themselves when they receive Ctrl+V.
		local image = wezterm.run_child_process({ probe })
		window:perform_action(image and act.SendKey({ key = "v", mods = "CTRL" }) or text_paste, pane)
	end)
end

config.keys = {
	{ key = "=", mods = "SUPER", action = act.IncreaseFontSize },
	{ key = "-", mods = "SUPER", action = act.DecreaseFontSize },
	{ key = "0", mods = "SUPER", action = act.ResetFontSize },
	{ key = "c", mods = "SUPER", action = act.CopyTo("Clipboard") },
	{ key = "v", mods = "SUPER", action = act.PasteFrom("Clipboard") },
	{ key = "q", mods = "SUPER", action = act.QuitApplication },
	-- One tab runs the tmux client: closing it closes the window, the session stays.
	{ key = "q", mods = "CTRL|SHIFT", action = act.CloseCurrentTab({ confirm = false }) },
	-- tmux.conf maps this to its previous and next window.
	{ key = "LeftArrow", mods = "SUPER", action = act.SendKey({ key = "LeftArrow", mods = "CTRL|ALT|SHIFT" }) },
	{ key = "RightArrow", mods = "SUPER", action = act.SendKey({ key = "RightArrow", mods = "CTRL|ALT|SHIFT" }) },
	{ key = "v", mods = "CTRL", action = paste },
	-- tmux's copy mode handles Ctrl+C.
	{ key = "c", mods = "CTRL", action = act.SendKey({ key = "c", mods = "CTRL" }) },
}
-- Windows and Omarchy own the Super key: Cmd's keys move to Ctrl+Shift there.
if is_windows or is_linux then
	for i = #config.keys, 1, -1 do
		local k = config.keys[i]
		if k.mods == "SUPER" then
			if k.key == "q" or k.key:find("Arrow") then
				table.remove(config.keys, i)
			else
				k.mods = "CTRL|SHIFT"
			end
		end
	end
end
-- Leaving fullscreen opts this window out of `fill`; entering opts back in.
table.insert(config.keys, {
	key = "Enter",
	mods = "ALT",
	action = wezterm.action_callback(function(window)
		local windowed, id = wezterm.GLOBAL.windowed or {}, tostring(window:window_id())
		windowed[id] = window:get_dimensions().is_full_screen or nil
		wezterm.GLOBAL.windowed = windowed
		window:toggle_fullscreen()
	end),
})

-- SHIFT+click opens a link in both mouse-reporting states, so the bypass is ALT.
config.bypass_mouse_reporting_modifiers = "ALT"

config.mouse_bindings = {
	{
		event = { Down = { streak = 1, button = "Left" } },
		mods = "CTRL|ALT|SUPER",
		action = act.StartWindowDrag,
	},
	{
		event = { Up = { streak = 1, button = "Left" } },
		mods = "SHIFT",
		action = act.OpenLinkAtMouseCursor,
	},
	{
		event = { Up = { streak = 1, button = "Left" } },
		mods = "SHIFT",
		mouse_reporting = true,
		action = act.OpenLinkAtMouseCursor,
	},
	{
		event = { Down = { streak = 1, button = "Left" } },
		mods = "SHIFT",
		action = act.Nop,
	},
	{
		event = { Down = { streak = 1, button = "Left" } },
		mods = "SHIFT",
		mouse_reporting = true,
		action = act.Nop,
	},
}

return config
