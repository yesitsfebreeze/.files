-- .files on Omarchy. Loaded by the one require line hooks/install-omarchy.sh
-- adds to bindings.lua; that file stays yours.

-- Omarchy's Super+C/V look for this tag, and its rule only knows "wezterm".
o.window("org\\.wezfurlong\\.wezterm", { tag = "+terminal" })

-- The cockpit takes the tmux key: there is one tmux session, `main`.
o.rebind("SUPER + ALT + RETURN", "Cockpit", { launch = "wezterm", focus = "^org.wezfurlong.wezterm$" })

-- Windows: no border, slightly round corners. The gaps stay Omarchy's.
hl.config({
  general = { border_size = 0 },
  decoration = { rounding = 5 },
})
