# .files on Omarchy

One command, on a fresh Omarchy install. Run it again at any time; it only
does what is missing:

    git clone https://github.com/yesitsfebreeze/.files ~/dev/dotfiles && sh ~/dev/dotfiles/dotfiles.sh --install

It asks for your password once, for pacman. Then press **Super+F5** for
the cockpit and **F5** inside it for the menu. `rr` pulls and deploys later.

## What is in this folder

| Path | What it does |
| --- | --- |
| `setup.sh` | Packages, font and backup. Sourced by `dotfiles.sh`. |
| `home/` | Files deployed on top of the shared `home/`, on Omarchy only. |
| `home/.config/hypr/dotfiles.lua` | The terminal screen, Super+F5 and Super+H, WezTerm's terminal tag and glass, borderless windows with 5px corners, and gaps that fit whole terminal cells. |
| `home/.config/spotify-flags.conf` | Spotify at 1x; Omarchy tells X11 apps to draw at 2x. |
| `home/.config/btop/machine.conf` | btop's settings for the machine overview. |
| `home/.config/omarchy/hooks/` | `theme-set` and `font-set`: the terminal follows the OS. |
| `home/.local/bin/theme-desktop` | The OS follows the terminal's scheme picker, live. |

`hooks/install-omarchy.sh` adds one `require("hypr.dotfiles")` line to
`~/.config/hypr/bindings.lua`; the rest of that file stays yours. It also removes
foot's default 14px padding and gives it WezTerm's font size.

## Where each tool comes from

- The Brewfile is the one list. `arch_packages` turns it into pacman names.
- Claude Code and Codex: `omarchy install ai cli`, so account switching works.
- tmux: the fork, built into `~/.local/bin`, ahead of Omarchy's own on PATH.
- tinty, tmux-mcp and Departure Mono: their GitHub releases.
- Mai and Shard: built from `~/dev/mai` and `~/dev/shard`. They are private, so
  run `gh auth login` first; without it the installer skips them and says so.
  Mai needs LLVM 17-22 and Arch ships a newer one, hence `llvm22` beside it and
  the `mai-clang` launcher.

## The terminal screen

WezTerm lives on a screen of its own, fullscreen and apart from the desktop.
**Swipe up with three fingers** or **Super+F5** goes there; swipe down, or
Super+F5 again, goes back. It starts at login, and again if you closed it. An app opened from there,
such as a link's browser, lands on the desktop. Omarchy's agent console had the
swipe before and stays on Super+` .

## The machine overview

**Swipe down with three fingers** brings up btop from below, fullscreen in
WezTerm with the same theme, font and wallpaper as the cockpit: processor, memory,
network, and the running programs with the heaviest on processor time first.
Swipe up goes back. It has its own settings in `~/.config/btop/machine.conf`.
The Omarchy menu had the swipe before and stays on Super+Space.

## Touchpad and Spotify

The touchpad clicks only when pressed: two fingers for right, three for middle.

The installer adds Spotify; you log in yourself. Closing its window leaves the
music playing, and the tray icon brings it back. That setting needs an account,
so it is made by the first deploy after you log in, while Spotify is closed.

## Shard on this laptop

**Super+H** (or Shard in the Omarchy menu): an agent on this laptop or on FEB,
status, sign in, start and stop. An agent started for a machine works on that one
only; if it is down, nothing starts.

On the hub this laptop (`omarchy`) offers two projects:

- `desktop`: open or focus an app, windows, workspaces, media, volume, brightness
  and themes (`omarchy/desktop`, in Mai). Fixed actions only, no commands or files;
  each one reads the new state back before it reports success.
- `dotfiles`: agent sessions only, so Claude Code or Codex can be started or
  resumed in this repository from another machine.

Hooks: `post-boot` reports when Shard is not ready, `post-update` checks what
.files relies on. Neither repairs or starts anything.

## The sphere

The dot beside the time on the bar is a chat with this laptop. **Hold Alt+Super** and say a command;
letting go sends it, and what was understood and then the answer show above the bar. **Tap Alt+Super**, or
click the dot, to open the chat with the microphone on: type or talk. Tapped again it sends and closes,
Enter sends and stays open, Escape closes without sending, Ctrl+N starts over, Ctrl+M turns the
microphone off and on. The dot grows with your voice and pulses while it works. Together with a third key,
Alt+Super stays the shortcut it was.

Behind it is this laptop's root Shard session: Claude Code started in `~/.shard`, with your own
settings, skills, hooks, Shard and tmux. It reads, runs and changes things like any session of yours.
Ordinary work runs by itself; risky steps are judged first, and one that needs your yes shows
up in the chat: Ctrl+Enter allows it, Ctrl+Backspace refuses. Ctrl+C stops what it is doing. It
keeps one conversation, also over a restart; `cd ~/.shard && claude --resume` continues it in a terminal.
Three minutes after the last use its processes end, unless it is still working.

It is an Omarchy shell plugin (`home/.config/omarchy/plugins/shard.sphere`). Superwhisper writes down
what you say, in the mode it is set to; the microphone is on only while the chat is open or the keys are held. The desktop's
actions come from Shard's `desktop` project, so an action added there is there at the next start. They run
through the main hub, so the background shows them, or through this laptop's own hub when the
main one is away. `SPHERE_MODEL` picks another model. Turn it off with `omarchy plugin disable shard.sphere`.

## Joining the Shard hub

The installer runs this machine's own hub as the user service `shard` and adds
Shard to Claude Code and Codex. Two things need the main hub's owner, once:

1. Let the machine in. Over Tailscale, then run `--install` again:

       tailscale ssh root@shard shard peer enroll omarchy
       (umask 077; tailscale ssh root@shard cat /root/.shard/state/relay-omarchy.json > ~/.shard/relay-omarchy.json)

   A machine that was enrolled before needs `shard peer revoke omarchy` first.
2. Let its agents in: `shard login https://shard.taild2c9f4.ts.net/mcp`, and
   approve the code it prints.

Nothing in `~/.shard` belongs in Git: it holds the credentials.

## Theme and font

The terminal and the desktop always share one theme, whichever side you change:

- `omarchy theme set` (or its menu) writes the theme's `colors.toml` as the
  tinty scheme `base16-omarchy-<theme>`, and `theme.sh` paints WezTerm, tmux and
  Neovim with it.
- F5 t s previews on the desktop too: bar, menus and open foot windows change
  with each row, and Esc puts them back. Enter makes the scheme the Omarchy
  theme `tinty` and keeps the wallpaper. Browsers, GTK apps and icons change on
  Enter only. `theme-desktop` does this; F5 t t (dark / light) goes through it.

F5 t w lists Omarchy's wallpapers and yours beside `~/wallpapers`. Enter puts the
picture behind the terminal and on the desktop (`wallpaper-desktop`); browsing
changes the terminal only, and `off` leaves the desktop alone.

A wallpaper changed in Omarchy goes behind the terminal too, with the terminal's
own blur, darkness and tint; of a video, its first frame. After `off` the terminal
stays without one until you pick one in F5 t w. `wallpaper-desktop.path` watches
for it.

The dock is hidden until the pointer reaches the bottom edge. `omarchy dock
visibility` changes that (`off` removes it), and a deploy keeps your choice.

`omarchy font set` also sets the WezTerm font. Departure Mono becomes
the system font on the first install only.

WezTerm follows Omarchy's transparency setting (Appearance > Windows): **Glassy**
is the see-through one, Transparent is nearly solid. On its fullscreen screen
too, where Hyprland would draw it solid.

## Undo

The settings that were there before the first deploy are in
`~/.local/state/dotfiles/backup`, Omarchy's Neovim config included. `omarchy
refresh tmux` would put Omarchy's tmux.conf back over ours; `rr` restores it.
