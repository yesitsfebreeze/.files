-- .files on Omarchy. Loaded by the one require line hooks/install-omarchy.sh
-- adds to bindings.lua; that file stays yours.

-- WezTerm is a terminal like Omarchy's own, whose rules only know "wezterm":
-- the tag is what Super+C/V look for, and the transparency is the one every
-- terminal gets, so `omarchy hyprland window transparency` covers it too.
o.window("org\\.wezfurlong\\.wezterm", { tag = "+terminal" })
o.transparent_window("org\\.wezfurlong\\.wezterm")

-- The cockpit takes the tmux key: there is one tmux session, `main`.
o.rebind("SUPER + ALT + RETURN", "Cockpit", { launch = "wezterm", focus = "^org.wezfurlong.wezterm$" })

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
