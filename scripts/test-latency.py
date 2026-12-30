#!/usr/bin/env python3
"""Behavioral tests using real Neovim and Git; no extra packages."""
import json
import os
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
BIN = ROOT / "home/.local/bin"
NVIM = ROOT / "home/.config/nvim/lua"
WINDOWS = os.name == "nt"


def run(args, **kwargs):
    return subprocess.run(args, check=True, capture_output=True, text=True, timeout=10, **kwargs).stdout.strip()


class Fixture(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="dotfiles-latency-test-")
        self.addCleanup(self.tmp.cleanup)
        self.home = Path(self.tmp.name)
        self.env = dict(os.environ, HOME=str(self.home), TMUX_PANE="%test", TERM="xterm-256color")
        for key in ("TMUX", "NVIM", "NVIM_LISTEN_ADDRESS"):
            self.env.pop(key, None)
        for kind in ("CONFIG", "CACHE", "DATA", "STATE"):
            self.env[f"XDG_{kind}_HOME"] = str(self.home / kind.lower())
        self.log = self.home / "opened"
        self.spy = self.home / ".local/bin/cockpit"
        self.spy.parent.mkdir(parents=True)
        self.spy.write_text(f"#!/bin/sh\nprintf 'open\\n' >> '{self.log.as_posix()}'\nexit 0\n", newline="\n")
        self.spy.chmod(0o755)

    def opens(self):
        return len(self.log.read_text().splitlines()) if self.log.exists() else 0

    def assert_opened(self):
        deadline = time.monotonic() + 2
        while self.opens() == 0 and time.monotonic() < deadline:
            time.sleep(0.01)
        self.assertEqual(self.opens(), 1)


class GitTests(Fixture):
    def test_parser(self):
        segment = runpy.run_path(str(BIN / "prompt-git"))["segment"]
        self.assertEqual(segment(b"# branch.head main\n"), "  main ")
        self.assertEqual(segment(b"# branch.head main\n1 M. file\n1 .M file\n? new\n"), "  main $!? ")
        self.assertEqual(segment(b"# branch.head (detached)\n"), "")
        self.assertEqual(segment(b"# branch.head main\nu UU conflict\n"), "  main $! ")

    def test_concurrent_refresh_and_lock_recovery(self):
        fakebin = self.home / "bin"
        fakebin.mkdir()
        calls = self.home / "git-calls"
        if WINDOWS:  # subprocess starts only an .exe there; .NET brings the compiler
            source = self.home / "git.cs"
            source.write_text('class P { static void Main() { System.IO.File.AppendAllText(@"' + str(calls) + '", "probe\\n");'
                              ' System.Threading.Thread.Sleep(200); System.Console.WriteLine("# branch.head main"); } }')
            run([os.path.expandvars(r"%SYSTEMROOT%\Microsoft.NET\Framework64\v4.0.30319\csc.exe"), "-nologo",
                 f"-out:{fakebin / 'git.exe'}", str(source)])
        else:
            fakegit = fakebin / "git"
            fakegit.write_text(f"#!{sys.executable}\nimport time,os\nwith open({str(calls)!r},'a') as f: f.write('probe\\n')\ntime.sleep(.2)\nprint('# branch.head main')\n")
            fakegit.chmod(0o755)
        env = dict(self.env, PATH=str(fakebin) + os.pathsep + os.environ["PATH"])
        cache = self.home / "cache"
        command = [sys.executable, str(BIN / "prompt-git"), str(self.home), str(cache)]
        workers = [subprocess.Popen(command, env=env) for _ in range(12)]
        for worker in workers:
            self.assertEqual(worker.wait(timeout=4), 0)
        self.assertEqual(calls.read_text().splitlines(), ["probe"])
        self.assertEqual(cache.read_text(), "  main ")
        os.utime(cache, (0, 0))
        with open(str(cache) + ".lock", "a") as lock:
            runpy.run_path(str(BIN / "prompt-git"))["lock_now"](lock)
            run(command, env=env)
            self.assertEqual(calls.read_text().splitlines(), ["probe"])
        run(command, env=env)
        self.assertEqual(calls.read_text().splitlines(), ["probe", "probe"])

    def test_failed_refresh_preserves_cache(self):
        refresh = runpy.run_path(str(BIN / "prompt-git"))["refresh"]
        cache = self.home / "cache"
        cache.write_text("  main ! ")
        os.utime(cache, (0, 0))
        with patch("subprocess.run", side_effect=subprocess.TimeoutExpired("git", 10)):
            with self.assertRaises(subprocess.TimeoutExpired):
                refresh(str(self.home), cache)
        self.assertEqual(cache.read_text(), "  main ! ")
        with patch("subprocess.run", return_value=subprocess.CompletedProcess([], 0, b"# branch.head main\n")):
            self.assertTrue(refresh(str(self.home), cache))

    def test_real_repository(self):
        repo = self.home / "repo"
        run(["git", "init", "-qb", "main", str(repo)])
        (repo / "file").write_text("first\n")
        run(["git", "-C", str(repo), "add", "."])
        run(["git", "-C", str(repo), "-c", "user.name=Test", "-c", "user.email=test@example.invalid", "commit", "-qm", "init"])
        (repo / "file").write_text("second\n")
        (repo / "new").write_text("untracked\n")
        cache = self.home / "cache"
        self.assertTrue(runpy.run_path(str(BIN / "prompt-git"))["refresh"](str(repo), cache))
        self.assertEqual(cache.read_text(), "  main !? ")


class NeovimTests(Fixture):
    def editor(self):
        self.socket = rf"\\.\pipe\{self.home.name}" if WINDOWS else str(self.home / "nvim.sock")
        init = self.home / "init.lua"
        init.write_text(f'''package.path = {json.dumps(str(NVIM / "?.lua"))} .. ";" .. package.path
vim.g.mapleader = " "
vim.opt.swapfile = false
vim.opt.softtabstop = 4
vim.opt.expandtab = true
require("config.cockpit")
''')
        self.nvim = subprocess.Popen(["nvim", "--headless", "-u", str(init), "-i", "NONE", "--listen", self.socket], env=self.env, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
        self.addCleanup(self.close_editor)
        end = time.monotonic() + 3
        while not os.path.exists(self.socket) and time.monotonic() < end:
            time.sleep(0.01)
        self.assertTrue(os.path.exists(self.socket))

    def close_editor(self):
        if self.nvim.poll() is None:
            self.nvim.terminate()
            try:
                self.nvim.wait(timeout=2)
            except subprocess.TimeoutExpired:
                self.nvim.kill()
                self.nvim.wait()
        self.nvim.stderr.close()

    def expr(self, expression):
        return run(["nvim", "--headless", "-u", "NONE", "-i", "NONE", "--server", self.socket, "--remote-expr", expression], env=self.env)

    def send(self, *steps):
        """Type keys; a number waits that many seconds. The editor keeps the time:
        starting a process per key takes longer than a double tap."""
        at, calls = 0, []
        for step in steps:
            if isinstance(step, str):
                calls.append(f"vim.defer_fn(function() vim.api.nvim_input({json.dumps(step)}) end, {round(at * 1000)})")
                at += 0.01
            else:
                at += step
        script = self.home / "keys.lua"
        script.write_text("\n".join(calls))
        self.expr(f"luaeval('dofile(_A)', {json.dumps(script.as_posix())})")
        time.sleep(at + 0.05)

    def test_insert_fast(self):
        self.editor()
        self.send("iabc ", 0.09, " ")
        self.assertEqual(json.loads(self.expr("json_encode(getline('.'))")), "abc")
        self.assert_opened()

    def test_insert_slow(self):
        self.editor()
        self.send("iabc ", 0.30, " ")
        self.assertEqual(json.loads(self.expr("json_encode(getline('.'))")), "abc  ")
        self.assertEqual(self.opens(), 0)

    def test_failed_open_preserves_input(self):
        self.spy.write_text("#!/bin/sh\nexit 1\n", newline="\n")
        self.editor()
        self.send("iabc ", 0.09, " ")
        deadline = time.monotonic() + 2
        while time.monotonic() < deadline:
            if json.loads(self.expr("json_encode(getline('.'))")) == "abc  ":
                break
            time.sleep(0.01)
        self.assertEqual(json.loads(self.expr("json_encode(getline('.'))")), "abc  ")
        self.assertEqual(self.opens(), 0)

    def test_preserves_indentation(self):
        self.editor()
        self.send("i    ", 0.6, " ", 0.09, " ")
        self.assertEqual(json.loads(self.expr("json_encode(getline('.'))")), "    ")
        self.assert_opened()

    def test_commandline_fast(self):
        self.editor()
        self.send(":echo ", 0.09, " ")
        self.assertEqual(json.loads(self.expr("json_encode(getcmdline())")), "echo")
        self.assert_opened()

    def test_cursor_round_trip(self):
        self.editor()
        self.send("iabc ", 0.07, "<Left><Right> ")
        self.assertEqual(json.loads(self.expr("json_encode(getline('.'))")), "abc  ")
        self.assertEqual(self.opens(), 0)

    def test_normal_mode_leader(self):
        self.editor()
        self.send("  ")
        self.assert_opened()
        self.assertEqual(self.expr("getline('.')"), "")


if __name__ == "__main__":
    unittest.main(verbosity=2)
