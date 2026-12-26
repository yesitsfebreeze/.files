# Terminal latency and double Space

In Neovim, tap Space twice 60–200 ms apart in Insert or command-line mode to open the cockpit. The first Space is typed at once; the completed gesture removes exactly that one, after checking that buffer, window, cursor, content and change counter are unchanged. Slower taps stay literal, and a failed launch puts the spaces back. In Normal mode it is the Space leader, twice. Everywhere else the cockpit is F5. (`config/cockpit.lua`)

The Git prompt uses one porcelain-v2 status query and a per-repository OS file lock shared across panes. Cache writes are atomic, freshness is 750 ms, and a failed refresh preserves the last good value. Locks release when their process exits. (`prompt-git`)

WezTerm uses WebGpu with 60 FPS limits; no rendering speedup was measured. A new WezTerm process is needed to switch renderers reliably.

```sh
python3 scripts/test-latency.py
```

The suite uses isolated Neovim processes and temporary Git repositories. The nushell gesture and the zsh cockpit reader it once covered are gone, and their tests with them.
