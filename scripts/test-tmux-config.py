#!/usr/bin/env python3
"""Exercise the deployed tmux configuration on isolated stock or custom servers.

TMUX_TEST_BIN=/path/to/tmux python3 scripts/test-tmux-config.py
TMUX_TEST_HOME=/path/to/home additionally tests deployed files.
"""
import json
import os
from pathlib import Path
import re
import select
import shutil
import subprocess
import tempfile
import time
import unittest

WINDOWS = os.name == 'nt'
if not WINDOWS:
    import pty
    import termios
    import tty

ROOT = Path(__file__).resolve().parents[1]
SOURCE = Path(os.environ.get('TMUX_TEST_HOME', ROOT / 'home'))
BINARY = Path(os.environ.get('TMUX_TEST_BIN', shutil.which('tmux'))).resolve()
# Git's shell runs the scripts on Windows, as tmux-windows.cmd sets it up.
UNIX = next(d / 'usr/bin' for d in Path(shutil.which('git')).resolve().parents if (d / 'usr/bin/sh.exe').exists()) \
    if WINDOWS else Path('/bin')
BASH, SH = (str(UNIX / f'{name}.exe') if WINDOWS else f'/bin/{name}' for name in ('bash', 'sh'))
TMP = None if WINDOWS else '/tmp'
if WINDOWS:
    os.environ.pop('COMSPEC', None)
    # The first /bin/cat runs before tmux.conf sets default-shell. Nu can't launch it.
    os.environ.update(ComSpec=SH, SHELL=SH, MSYS2_ARG_CONV_EXCL='/dev/con', MSYS='winsymlinks:nativestrict')


def posix(path):
    return Path(path).as_posix()


class Client:
    def __init__(self, command, env):
        self.master, self.slave = pty.openpty()
        tty.setraw(self.slave)
        termios.tcsetwinsize(self.slave, (30, 120))
        self.name = os.ttyname(self.slave)
        self.output = b""
        self.process = subprocess.Popen(command, stdin=self.slave, stdout=self.slave,
                                        stderr=self.slave, env=env, preexec_fn=lambda: os.login_tty(0))
        self.pump(.1)

    def send(self, text):
        os.write(self.master, text.encode())

    def pump(self, duration=.02):
        end = time.monotonic() + duration
        while time.monotonic() < end:
            if select.select([self.master], [], [], .005)[0]:
                data = os.read(self.master, 65536)
                self.output += data
                if b'\x1b[6n' in data:
                    self.send('\x1b[1;1R')

    def close(self):
        self.process.terminate()
        os.close(self.master)
        os.close(self.slave)
        try:
            self.process.wait(timeout=1)
        except subprocess.TimeoutExpired:
            self.process.kill()
            self.process.wait(timeout=1)


class WindowsClient:
    """No pty there: the client runs in a pane of a second tmux, which types for it."""
    def __init__(self, command, env):
        self.file = Path(env['HOME']) / f'client-{time.monotonic_ns()}'
        self.outer = [str(BINARY), '-S', posix(self.file) + '.sock']
        self.env, self.seen = env, 0
        known = self.names(command)
        self.run('-f', '/dev/null', 'new-session', '-d', '-x', '120', '-y', '30', 'cat')
        self.run('set', '-g', 'status', 'off', ';', 'set', '-g', 'remain-on-exit', 'on',
                 ';', 'pipe-pane', '-O', f"cat > '{posix(self.file)}'")
        self.run('respawn-pane', '-k', ' '.join(f"'{posix(c)}'" for c in command))
        end = time.monotonic() + 10
        while not (new := self.names(command) - known):
            if time.monotonic() > end:
                raise AssertionError('no client: ' + self.run('capture-pane', '-p'))
            time.sleep(.05)
        self.name = new.pop()
        self.output = b""
        self.pump(.3)

    def names(self, command):
        return set(subprocess.run(command[:3] + ['list-clients', '-F', '#{client_name}'], env=self.env,
                                  capture_output=True, encoding='utf-8').stdout.split())

    def run(self, *args):
        return subprocess.run(self.outer + list(args), env=self.env, capture_output=True,
                              encoding='utf-8', timeout=10).stdout

    def send(self, text):
        self.run('send-keys', '-H', *(f'{b:02x}' for b in text.encode()))

    def pump(self, duration=.02):
        time.sleep(duration)
        if self.file.exists():
            data = self.file.read_bytes()
            self.output += data[self.seen:]
            self.seen = len(data)

    def close(self):
        self.run('kill-server')


class Config(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix='tmux-config-', dir=TMP, ignore_cleanup_errors=WINDOWS)
        self.addCleanup(self.tmp.cleanup)
        self.home = Path(self.tmp.name)
        self.bin = self.home / '.local/bin'
        self.bin.mkdir(parents=True)
        if not WINDOWS:
            (self.bin / 'tmux').symlink_to(BINARY)
        for name in ['cockpit', 'tmux-zen', 'tmux-copy-open-link', *(['tmux-paint', 'tmux-poll', 'tmux-git', 'tmux-sys'] if WINDOWS else [])]:
            shutil.copy2(SOURCE / '.local/bin' / name, self.bin / name)
        self.conf = self.home / '.config/tmux'
        shutil.copytree(SOURCE / '.config/tmux', self.conf)
        shutil.copytree(SOURCE / '.config/shell', self.conf.parent / 'shell')
        theme = self.home / '.config/tinted-theming/tinty/theme.sh'
        theme.parent.mkdir(parents=True)
        theme.write_text('#!/bin/sh\nexit 0\n', encoding='utf-8', newline='\n')
        theme.chmod(0o755)
        path = [str(self.bin), str(BINARY.parent), str(UNIX), os.environ['PATH']] if WINDOWS else \
            [str(self.bin), '/opt/homebrew/bin', '/usr/bin', '/bin']
        self.env = dict(os.environ, HOME=posix(self.home), XDG_CONFIG_HOME=posix(self.home / '.config'),
                        XDG_CACHE_HOME=posix(self.home / '.cache'), XDG_DATA_HOME=posix(self.home / '.data'),
                        TMUX=posix(self.home / 'socket') + ',0,0', TERM='xterm-256color',
                        PATH=os.pathsep.join(path))
        self.cmd = [str(BINARY), '-S', posix(self.home / 'socket')]
        self.tmux('-f', '/dev/null', 'new-session', '-d', '-s', 'check', '/bin/cat')
        self.addCleanup(lambda: subprocess.run(self.cmd + ['kill-server'], capture_output=True))
        self.tmux('source-file', str(self.conf / 'tmux.conf'))
        self.tmux('set', '-g', 'default-shell', posix(SH), ';', 'set', '-g', 'default-command', '/bin/cat',
                  ';', 'set', '-g', 'status-left', '#{E:@mode} #{E:@hint}',
                  ';', 'set', '-gw', 'pane-border-format', '')
        self.client = self.attach()

    def attach(self):
        c = (WindowsClient if WINDOWS else Client)(self.cmd + ['attach', '-t', 'check'], dict(self.env, TMUX=''))
        self.addCleanup(c.close)
        return c

    def tmux(self, *args):
        result = subprocess.run(self.cmd + list(args), env=self.env, capture_output=True, encoding='utf-8', timeout=10)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        return result.stdout.strip()

    def run_script(self, name, *args, check=True):
        return subprocess.run([BASH, posix(self.bin / name), *args], env=self.env,
                              check=check, capture_output=True, encoding='utf-8', timeout=10)

    def state(self, fmt, client=None):
        return self.tmux('display', '-p', '-c', (client or self.client).name, '-t', 'check', fmt)

    def wait(self, predicate):
        end = time.monotonic() + 3
        while time.monotonic() < end:
            self.client.pump()
            if predicate():
                return
        self.fail('timed out waiting for tmux state')

    def table(self, name, client=None):
        self.tmux('switch-client', '-c', (client or self.client).name, '-T', name)

    def test_splits_focus_and_accept_typing(self):
        for table in ['cockpit', 'cockpit-p', 'jump']:
            for modifier in [2, 3]:
                for arrow in 'ABCD':
                    with self.subTest(table=table, modifier=modifier, arrow=arrow):
                        original = self.state('#{pane_id}')
                        self.table(table)
                        self.client.send(f'\x1b[1;{modifier}{arrow}')
                        self.wait(lambda: self.state('#{pane_id}') != original)
                        pane = self.state('#{pane_id}')
                        self.assertEqual(self.state('#{client_key_table}'), 'root')
                        self.client.send('ready-to-type\n')
                        self.wait(lambda: 'ready-to-type' in self.tmux('capture-pane', '-p', '-t', pane))
                        self.tmux('kill-pane', '-t', pane)

    def test_fast_menu_keys_and_navigation(self):
        self.client.send('\x1b[15~pj')  # F5, pane, split down, without delays
        self.wait(lambda: self.state('#{window_panes}') == '2')
        self.assertEqual(self.state('#{client_key_table}'), 'root')
        old = self.state('#{pane_id}')
        self.client.send('\x1b[15~\x1b[A')
        self.wait(lambda: self.state('#{pane_id}') != old)
        self.assertEqual(self.state('#{client_key_table}'), 'jump')
        self.client.send('\r')
        self.wait(lambda: self.state('#{client_key_table}') == 'root')

    def click(self, column):
        self.client.pump(.1)  # ranges exist once the status line is redrawn
        self.client.send(f'\x1b[<0;{column};30M\x1b[<0;{column};30m')

    def test_menu_entries_are_clickable(self):
        self.tmux('set', '-g', 'status-left', '#[range=user|F5]MENU#[norange]#{E:@hint}')
        self.client.pump(.1)
        self.click(2)
        self.wait(lambda: self.state('#{client_key_table}') == 'cockpit')
        text = lambda: re.sub(r'#\[[^]]*\]', '', self.state('MENU#{E:@hint}'))
        self.click(text().index('+window') + 2)
        self.wait(lambda: self.state('#{client_key_table}') == 'cockpit-w')
        self.click(text().index('back') + 1)
        self.wait(lambda: self.state('#{client_key_table}') == 'cockpit')
        self.click(text().index('+pane') + 2)
        self.wait(lambda: self.state('#{client_key_table}') == 'cockpit-p')
        panes = self.state('#{window_panes}')
        self.click(text().index('split right') + 1)
        self.wait(lambda: self.state('#{window_panes}') != panes)
        self.assertEqual(self.state('#{client_key_table}'), 'root')

    def test_menus_are_client_local(self):
        other = self.attach()
        self.table('cockpit')
        self.client.send('p')
        self.wait(lambda: self.state('#{client_key_table}') == 'cockpit-p')
        self.table('cockpit', other)
        other.send('w'); other.pump(.05)
        self.assertIn('pane ›', self.state('#{E:@hint}'))
        self.assertIn('window ›', self.state('#{E:@hint}', other))
        self.assertEqual(self.state('#{E:@mode}'), 'COCKPIT')
        self.client.send('\x7f')
        self.wait(lambda: self.state('#{client_key_table}') == 'cockpit')
        self.client.send('?')
        self.wait(lambda: self.state('#{client_key_table}') == 'root')
        self.assertNotIn('?', self.tmux('capture-pane', '-p'))

    def test_exact_window_numbers(self):
        self.tmux('new-window', '-d', '-t', 'check:30')
        self.client.send('\x1b[15~3')
        self.wait(lambda: self.state('#{window_index}') == '3')
        self.client.send('\x1b[15~9')
        self.wait(lambda: self.state('#{window_index}') == '9')
        self.client.send('\x1b[15~3')
        self.wait(lambda: self.state('#{window_index}') == '3')
        self.assertEqual(self.state('#{session_windows}'), '4')

    def test_shift_number_jumps_to_pane(self):
        for _ in range(2):
            self.tmux('split-window', '-h', '-t', 'check')
        for key, pane in (('!', '1'), ('#', '3'), ('@', '2'), ('$', '2')):  # there is no pane 4
            self.client.send('\x1b[15~' + key)
            self.client.pump(.1)
            self.wait(lambda: self.state('#{pane_index} #{client_key_table}') == pane + ' root')

    def test_clipboard_sink(self):
        self.assertEqual(self.tmux('show', '-sv', 'set-clipboard'), 'external' if WINDOWS else 'off')
        self.assertEqual(self.tmux('show', '-gv', '@copy-pipe'), '' if WINDOWS else 'pbcopy')

    def test_reload_and_bad_json(self):
        for _ in range(2):
            self.tmux('source-file', str(self.conf / 'tmux.conf'))
        self.assertEqual(self.tmux('show', '-gv', 'update-environment').splitlines().count('XDG_CONFIG_HOME'), 1)
        keys = self.tmux('list-keys', '-T', 'cockpit')
        (self.conf / 'cockpit.json').write_text('{bad json', encoding='utf-8', newline='\n')
        self.assertNotEqual(self.run_script('cockpit', 'gen', check=False).returncode, 0)
        self.assertEqual(self.tmux('list-keys', '-T', 'cockpit'), keys)

    def test_shell_action_is_literal_and_open_entrypoint(self):
        path = self.conf / 'cockpit.json'
        menu = json.loads(path.read_text(encoding='utf-8'))
        menu['a'] = {'label': 'test', 'shell': 'literal $HOME `date` "quote" 90% ; text'}
        path.write_text(json.dumps(menu), encoding='utf-8', newline='\n')
        self.run_script('cockpit', 'gen')
        self.run_script('cockpit', '--open')
        self.client.send('a')
        self.wait(lambda: menu['a']['shell'] in self.tmux('capture-pane', '-p'))
        self.assertEqual(self.state('#{client_key_table}'), 'root')

    def test_zen_split_keeps_focus(self):
        if not self.state('#{pane-border-type}'):
            self.skipTest('visual parity check requires the custom pane-frame build')
        self.run_script('tmux-zen', 'toggle')
        self.wait(lambda: self.state('#{@zen_col}') != '')
        original = self.state('#{pane_id}')
        self.client.send('\x1b[15~\x1b[1;2C')
        self.wait(lambda: self.state('#{pane_id}') != original)
        pane = self.state('#{pane_id}')
        self.wait(lambda: self.state('#{@zen_col}') != '')
        self.assertEqual(self.state('#{client_key_table}'), 'root')
        self.assertNotEqual(self.state('#{@zen_spacer}'), '1')
        self.client.send('zen-typing\n')
        self.wait(lambda: 'zen-typing' in self.tmux('capture-pane', '-p', '-t', pane))
        self.run_script('tmux-zen', 'toggle')
        self.wait(lambda: self.state('#{window_panes}') == '2')
        self.assertEqual(self.state('#{pane_id}'), pane)

    def test_popup_and_wezterm_actions(self):
        # The launcher receives the invoking client, pane, cwd and command.
        modal = self.bin / 'modal'
        modal.write_text('#!/bin/sh\nprintf "%s\\n" "$@" > "$HOME/modal-args"\n', encoding='utf-8', newline='\n')
        modal.chmod(0o755)
        pane = self.state('#{pane_id}')
        cwd = self.state('#{E:@cwd}')
        self.client.send('\x1b[15~gl')
        out = self.home / 'modal-args'
        self.wait(lambda: out.exists())
        self.assertEqual(out.read_text(encoding='utf-8').splitlines(), [self.client.name, pane, cwd, 'lazygit', 'border'])
        self.assertEqual(self.state('#{client_key_table}'), 'root')
        self.client.output = b''
        self.client.send('\x1b[15~u0')  # font reset: base64 "reset"
        self.wait(lambda: b'\x1b]1337;SetUserVar=wez=cmVzZXQ=\x07' in self.client.output)

    RULE = '\u2500' * 40 + '\n'
    PROMPT = RULE + '\u276f \n' + RULE
    SCREENS = {
        'idle': 'Esc to cancel, 1. Yes\n\u273b Brewed for 57s \u00b7 done 11:35 AM\n' + PROMPT + '  \u23f5\u23f5 bypass permissions on\n',
        'working': '\u00b7 Gallivanting\u2026 (53s \u00b7 \u2193 4.6k tokens)\n' + PROMPT + '  \u23f5\u23f5 bypass permissions on \u00b7 esc to interrupt\n',
        'blocked': RULE + ' Bash command\n Do you want to proceed?\n \u276f 1. Yes\n   2. No\n Esc to cancel \u00b7 Tab to amend\n',
        'asking': RULE + ' Which one?\n \u276f 1. This\n Enter to select \u00b7 \u2191/\u2193 to navigate \u00b7 Esc to cancel\n',
    }

    def agents_setup(self):
        for name in ['tmux-agents', 'tmux-claude-state', 'tmux-slot', 'tv-go', 'modal']:
            shutil.copy2(SOURCE / '.local/bin' / name, self.bin / name)
        for name in ['claude', 'codex']:  # tmux names a pane by the program's argv
            shutil.copy2(UNIX / 'cat.exe' if WINDOWS else shutil.which('cat'), self.bin / (name + '.exe' * WINDOWS))

    def agent(self, screen, kind='claude', title='task', target='check'):
        path = self.home / f'screen-{screen}'
        path.write_text(self.SCREENS.get(screen, screen), encoding='utf-8', newline='\n')
        pane = self.tmux('new-window', '-d', '-P', '-F', '#{pane_id}', '-t', target + ':',
                         f'exec {posix(self.bin)}/{kind} {posix(path)} -')
        self.tmux('select-pane', '-t', pane, '-T', title)
        self.wait(lambda: self.tmux('display', '-p', '-t', pane, '#{pane_current_command}') == kind
                  and (kind == 'codex' or self.tmux('capture-pane', '-p', '-t', pane)))
        return pane

    def agents(self, origin=''):
        out = subprocess.run([SH, posix(self.bin / 'tmux-agents')], env=dict(self.env, TV_ALL_ORIGIN=origin),
                             check=True, capture_output=True, encoding='utf-8', timeout=10).stdout
        rows = [re.sub(r'\x1b\[[0-9;]*m', '', r).split('\t') for r in out.splitlines()]
        return [(pane, text.split()[0]) for pane, text in rows]

    def hook(self, pane, state=''):
        subprocess.run([SH, posix(self.bin / 'tmux-claude-state'), *([state] if state else [])],
                       env=dict(self.env, TMUX_PANE=pane), check=True, timeout=5)

    def test_agents_by_screen_most_urgent_first(self):
        self.agents_setup()
        idle, working = self.agent('idle'), self.agent('working')
        blocked, asking = self.agent('blocked'), self.agent('asking')
        self.hook(idle, 'waiting')  # the reminder after a finished turn is no question
        rows = self.agents()
        self.assertEqual({p: s for p, s in rows}, {idle: 'idle', working: 'working', blocked: 'blocked', asking: 'blocked'})
        self.assertEqual([s for _, s in rows], ['blocked', 'blocked', 'working', 'idle'])
        self.assertEqual(self.agents(origin=blocked)[-1], (blocked, 'blocked'))

    def test_agents_codex_by_title(self):
        self.agents_setup()
        panes = {self.agent('x', 'codex', t): s for t, s in
                 [('Action Required', 'blocked'), ('\u280b shard', 'working'), ('shard', 'idle')]}
        self.assertEqual(dict(self.agents()), panes)

    def test_agents_done_until_looked_at(self):
        self.agents_setup()
        pane = self.agent('idle')
        self.assertEqual(self.agents(), [(pane, 'idle')])
        self.hook(pane, 'done')
        self.assertEqual(self.agents(), [(pane, 'done')])
        self.hook(pane, 'waiting')
        self.assertEqual(self.agents(), [(pane, 'done')])
        self.client.pump(1.1)  # stamps are whole seconds
        self.tmux('set', '-g', 'focus-events', 'on')
        self.client.send('\x1b[15~' + self.tmux('display', '-p', '-t', pane, '#{window_index}'))
        self.wait(lambda: self.state('#{pane_id}') == pane)
        self.wait(lambda: self.agents() == [(pane, 'idle')])
        # A turn that ends while you watch is seen once you leave by a key.
        self.client.pump(1.1)
        self.hook(pane, 'done')
        self.client.pump(1.1)
        self.client.send('\x1b[15~5')  # a new window
        self.wait(lambda: self.state('#{pane_id}') != pane)
        self.wait(lambda: self.agents() == [(pane, 'idle')])
        self.hook(pane)
        self.assertEqual(self.tmux('show', '-pqv', '-t', pane, '@done'), '')

    def test_f5_0_goes_to_the_agent(self):
        if not shutil.which('fzf'):
            self.skipTest('needs fzf')
        self.agents_setup()
        self.tmux('set-environment', '-g', 'TMUX_TMPDIR', str(self.home))  # modal's own server
        self.tmux('set-environment', '-g', 'HOME', str(self.home))
        self.tmux('set-environment', '-g', 'PATH', self.env['PATH'])
        self.addCleanup(lambda: subprocess.run([str(BINARY), '-L', 'modal', 'kill-server'], capture_output=True,
                                               env=dict(self.env, TMUX='', TMUX_TMPDIR=str(self.home))))
        self.agent('working')
        blocked = self.agent('blocked')
        self.client.output = b''
        self.client.send('\x1b[15~0')
        self.wait(lambda: b'agents>' in self.client.output)
        self.client.pump(2.5)  # over a live refresh
        self.client.send('\r')
        self.wait(lambda: self.state('#{pane_id}') == blocked)
        # From another session the pane is swapped in.
        self.tmux('new-session', '-d', '-s', 'other', '/bin/cat')
        far = self.agent('asking', target='other')
        subprocess.run([SH, posix(self.bin / 'tmux-agents'), 'go', far], check=True, timeout=5,
                       env=dict(self.env, TV_ALL_ORIGIN=blocked))
        self.assertEqual(self.state('#{pane_id}'), far)

    def test_inactive_pane_keeps_the_terminal_background(self):
        # The program in the pane asks for a background of its own.
        pane = self.tmux('split-window', '-d', '-h', '-P', '-F', '#{pane_id}', '-t', 'check',
                         r"printf '\033]11;#292828\033\\asked'; exec cat")
        self.wait(lambda: 'asked' in self.tmux('capture-pane', '-p', '-t', pane))
        self.client.pump(.3)
        self.client.output = b''
        self.tmux('refresh-client', '-t', self.client.name)
        self.client.pump(.3)
        self.assertEqual(self.tmux('display', '-p', '-t', pane, '#{pane_bg}'), 'terminal')
        self.assertNotRegex(self.client.output, rb'48[;:]2[;:]+41[;:]40[;:]40')

    def test_windows_server_starts_no_jobs(self):
        # Each `#()` blocks the native server's only thread, and a redraw repeats it.
        if not WINDOWS:
            self.skipTest('jobs do not block elsewhere')
        self.tmux('source-file', str(self.conf / 'tmux.conf'))
        for scope, option in [('-gv', 'status-left'), ('-gv', 'status-right'), ('-gwv', 'pane-border-format')]:
            self.assertNotIn('#(', self.tmux('show', scope, option))
        repo = self.home / 'repo'
        subprocess.run(['git', 'init', '-q', '-b', 'polled', str(repo)], check=True)
        subprocess.run(['git', '-C', str(repo), '-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-q',
                        '--allow-empty', '-m', 'x'], check=True)
        pane = self.tmux('split-window', '-P', '-F', '#{pane_id}', '-t', 'check', '-c', posix(repo), '/bin/cat')
        def until(predicate):
            end = time.monotonic() + 20
            while not predicate():
                self.assertLess(time.monotonic(), end, 'tmux-poll wrote nothing')
                time.sleep(.2)
        until(lambda: self.tmux('show', '-pqv', '-t', pane, '@git').startswith('polled'))
        until(lambda: 'cpu' in self.tmux('show', '-gqv', '@sys'))
        # A reload leaves one poller, the newer.
        first = self.tmux('show', '-gv', '@poll')
        self.tmux('source-file', str(self.conf / 'tmux.conf'))
        until(lambda: self.tmux('show', '-gv', '@poll') != first)
        until(lambda: first not in subprocess.run(['tasklist', '/fi', f'pid eq {first}', '/fo', 'csv', '/nh'],
                                                  capture_output=True, encoding='utf-8', errors='replace').stdout)

    def test_native_pane_count(self):
        self.tmux('new-session', '-d', '-s', 'other', '/bin/cat')
        self.tmux('split-window', '-h', '-t', 'check')
        pane = self.state('#{pane_id}')
        count = '#{n:#{S:#{W:#{P:#{?#{E:@real-pane},x,}}}}}'
        self.assertEqual(self.state(count), '3')
        self.tmux('set', '-p', '-t', pane, '@zen_spacer', '1')
        self.assertEqual(self.state(count), '2')
        self.tmux('kill-pane', '-t', pane)
        self.assertEqual(self.state(count), '2')

    def test_lone_border_hooks(self):
        if not self.state('#{window_layout}').startswith('{'):
            self.skipTest('3.7c resolves layout hooks to another session after killing its active pane')
        self.tmux('new-session', '-d', '-s', 'other', '/bin/cat')
        self.tmux('split-window', '-h', '-t', 'check')
        pane = self.state('#{pane_id}')
        self.tmux('kill-pane', '-t', pane)
        self.wait(lambda: self.state('#{pane-active-border-style}') == 'fg=colour7,hidden')
        self.assertEqual(self.state('#{pane-border-status}'), 'top')
        self.tmux('split-window', '-h', '-t', 'check')
        self.wait(lambda: 'hidden' not in self.state('#{pane-active-border-style}'))


class OpenLink(unittest.TestCase):
    def test_urls_and_copy_fallback_without_character_processes(self):
        with tempfile.TemporaryDirectory(prefix='tmux-url-', dir=TMP, ignore_cleanup_errors=WINDOWS) as tmp:
            path = Path(tmp)
            (path / 'tmux').write_text("#!/bin/bash\nprintf '%s\\n' \"$*\" >> \"$CALLS\"\nif [[ $1 == display ]]; then printf '%s\\n%s|%s\\n' \"$LINK\" \"$CX\" \"$LINE\"; fi\n", encoding='utf-8', newline='\n')
            (path / 'open').write_text("#!/bin/sh\nprintf '%s' \"$1\" > \"$OPENED\"\n", encoding='utf-8', newline='\n')
            for name in ['tmux', 'open']:
                (path / name).chmod(0o755)
            cases = [
                ('https://osc.example/a|b', '', 0, 'https://osc.example/a|b'),
                ('', 'see https://example.com/a.', 8, 'https://example.com/a'),
                ('', 'https://example.com/' + 'a' * 400, 30, 'https://example.com/' + 'a' * 400),
                ('', 'ordinary text', 3, ''),
                ('', 'ordinary text', 8, ''),
                ('', '', 0, ''),
            ]
            for link, line, cx, expected in cases:
                with self.subTest(line=line[:40], link=link):
                    calls, opened = path / 'calls', path / 'opened'
                    calls.unlink(missing_ok=True); opened.unlink(missing_ok=True)
                    env = dict(os.environ, PATH=os.pathsep.join([str(path), *([str(UNIX)] if WINDOWS else ['/usr/bin', '/bin'])]), CALLS=str(calls),
                               OPENED=str(opened), LINK=link, LINE=line, CX=str(cx))
                    subprocess.run([BASH, posix(SOURCE / '.local/bin/tmux-copy-open-link'), '%1'],
                                   env=env, check=True, timeout=5)
                    rows = [r for r in calls.read_text(encoding='utf-8').splitlines() if r.startswith(('display ', 'send-keys '))]
                    self.assertEqual(len(rows), 2)
                    if expected:
                        until = time.monotonic() + 1
                        while not opened.exists() and time.monotonic() < until:
                            time.sleep(.005)
                        self.assertEqual(opened.read_text(encoding='utf-8'), expected)
                        self.assertIn('-X cancel', rows[-1])
                    else:
                        self.assertFalse(opened.exists())
                        self.assertIn('copy-pipe-and-cancel', rows[-1])


if __name__ == '__main__':
    print(f'Testing {BINARY} with {SOURCE}', flush=True)
    unittest.main()
