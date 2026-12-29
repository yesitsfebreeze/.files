// The one that answers and works: this laptop's root Shard session. It is Claude Code in the Shard home,
// with the user's own settings, skills, hooks and servers, and the desktop's actions beside them.
import { spawn } from "node:child_process";
import { existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { createInterface } from "node:readline";

const PROMPT = `You are the root Shard session of this laptop, reached through a small sphere on its desktop (Omarchy: Arch, Hyprland). The user types or speaks to you; speech may be misheard, so read for what was meant, and ask one short question when a mishearing would matter. You work on this PC: read, search, run, change and build things here, and reach the other machines and projects through Shard.

- Answer in the user's language, in one to three short sentences unless asked for more. Plain text, no Markdown: it is shown in a small window.
- Asked to show something or lead to it: put it on the screen. The desktop tools open apps, focus windows and set volume, brightness, theme and workspace. Settings pages open with \`omarchy menu summon <page>\` (setup.network, setup.region, appearance.theme, trigger.capture ...) or \`omarchy-shell shell toggle omarchy.<audio|bluetooth|monitor|network|power>\`; both print nothing when they worked. Summoning a menu entry that is an action runs it, shutdown included: check an entry in $OMARCHY_PATH/default/omarchy/omarchy-menu.jsonc and only summon one without an "action".
- The user's terminals are in tmux: \`tmux list-panes -a\`, \`tmux capture-pane -p -t <pane>\`. Other agents work in some of them; type into a pane only when asked to.
- Code lives in ~/dev, this desktop's configuration in ~/dev/dotfiles. For desktop changes use the omarchy skills.
- Do not delete, overwrite, push, send or shut down anything that was not clearly asked for.
- Say something happened only when you saw that it did.`;

const state = join(process.env.XDG_STATE_HOME ?? join(homedir(), ".local/state"), "shard-sphere");
const memory = join(state, "session");

export function assistant({ emit, model = process.env.SPHERE_MODEL ?? "sonnet" }) {
	const accounts = join(homedir(), ".local/state/omarchy/agent-accounts/bin/claude");
	const claude = existsSync(accounts) ? accounts : "claude";
	const desktop = join(import.meta.dirname, "desktop.mjs");
	const asked = new Map(); // permissions waiting for the user
	let child;
	let session = existsSync(memory) ? readFileSync(memory, "utf8").trim() : "";
	let unsaid = []; // questions this process has not answered yet
	let answer = "";
	let requests = 0;

	const tell = (message) => child?.stdin.write(`${JSON.stringify(message)}\n`);
	const put = (text) => tell({ type: "user", message: { role: "user", content: text } });

	const start = () => {
		if (child) return;
		const resumed = session;
		// A session of its own, not a part of whatever started the desktop.
		const env = Object.fromEntries(Object.entries(process.env).filter(([name]) => !/^(CLAUDE(CODE|_CODE)|TMUX)/.test(name)));
		const mine = (child = spawn(claude, [
			"-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
			"--model", model, "--append-system-prompt", PROMPT,
			// Ordinary work runs, risky steps are judged first, and what needs a yes comes to the sphere.
			"--permission-mode", "auto", "--permission-prompt-tool", "stdio",
			"--mcp-config", JSON.stringify({ mcpServers: { desktop: { command: process.execPath, args: [desktop] } } }),
			// These need a terminal to answer in.
			"--disallowedTools", "AskUserQuestion", "EnterPlanMode",
			"--allowedTools", "mcp__desktop",
			...(resumed ? ["--resume", resumed] : []),
		], { cwd: join(homedir(), ".shard"), env, stdio: ["pipe", "pipe", "pipe"] }));
		let problem = "";
		let answered = false;
		mine.stdin.on("error", () => {});
		mine.stderr.on("data", (chunk) => { problem = (problem + chunk).slice(-500); });
		const gone = (why) => {
			if (child !== mine) return;
			child = undefined;
			for (const id of asked.keys()) emit({ type: "settled", id });
			asked.clear();
			// The conversation it should continue is no longer there: begin a new one with the same question.
			if (resumed && !answered && /No conversation found/i.test(problem)) {
				forget();
				start();
				return unsaid.forEach(put);
			}
			if (unsaid.length) emit({ type: "error", text: why || "The assistant stopped" });
			unsaid = [];
			answer = "";
		};
		mine.on("error", (error) => gone(error.message));
		mine.on("close", () => gone(problem.trim().split("\n").pop()));
		createInterface({ input: mine.stdout }).on("line", (line) => {
			if (child !== mine) return;
			let said;
			try {
				said = JSON.parse(line);
			} catch {
				return;
			}
			answered ||= said.type === "stream_event";
			hear(said);
		});
	};

	const hear = (said) => {
		if (said.type === "stream_event" && !said.parent_tool_use_id) {
			const { type, content_block: block, delta } = said.event;
			if (type === "content_block_start" && block.type === "text" && answer) say("\n");
			if (type === "content_block_delta" && delta.type === "text_delta") say(delta.text);
		} else if (said.type === "assistant") {
			for (const block of said.message.content) {
				if (block.type !== "tool_use") continue;
				emit({ type: "tool", name: brief(block) });
				if (leads(block)) emit({ type: "leads" });
			}
		} else if (said.type === "control_request" && said.request.subtype === "can_use_tool") {
			const { tool_name: name, input, description } = said.request;
			asked.set(said.request_id, input);
			emit({ type: "ask", id: said.request_id, name: name.replace(/^mcp__/, ""), why: description ?? "", text: (input.command ?? input.file_path ?? JSON.stringify(input)).slice(0, 1500) });
		} else if (said.type === "control_cancel_request") {
			if (asked.delete(said.request_id)) emit({ type: "settled", id: said.request_id });
		} else if (said.type === "result") {
			session = said.session_id ?? session;
			mkdirSync(state, { recursive: true });
			writeFileSync(memory, session);
			unsaid.shift();
			if (said.subtype === "success" && !said.is_error) emit({ type: "done", busy: unsaid.length > 0 });
			else emit({ type: "error", text: stopping ? "Stopped." : String(said.result ?? said.subtype).slice(0, 500) });
			stopping = false;
			answer = "";
		}
	};
	let stopping = false;
	const say = (text) => {
		answer += text;
		emit({ type: "delta", text });
	};
	/** What a tool call does, in a few words. */
	const brief = ({ name, input }) => String(input?.description ?? input?.file_path ?? input?.pattern ?? input?.query ?? name.replace(/^mcp__/, "").replaceAll("__", " ")).split("\n")[0].slice(0, 90);
	/** Whether this puts something else on the screen, which the chat would cover. */
	const leads = ({ name, input }) => /__desktop__(open_app|focus_window|workspace)$/.test(name) || /^\s*omarchy(-shell shell (toggle|summon) omarchy\.| menu (summon|keybindings))/.test(input?.command ?? "");

	const end = () => {
		const mine = child;
		child = undefined;
		unsaid = [];
		asked.clear();
		answer = "";
		mine?.kill();
	};
	const forget = () => {
		session = "";
		rmSync(memory, { force: true });
	};
	return {
		start,
		busy: () => unsaid.length > 0,
		ask(text) {
			unsaid.push(text);
			start();
			put(text);
		},
		/** The user's yes or no to one step. */
		settle(id, yes) {
			const input = asked.get(id);
			if (!asked.delete(id)) return;
			const response = yes ? { behavior: "allow", updatedInput: input } : { behavior: "deny", message: "The user refused this step." };
			tell({ type: "control_response", response: { subtype: "success", request_id: id, response } });
			emit({ type: "settled", id });
		},
		interrupt() {
			if (!unsaid.length) return;
			stopping = true;
			tell({ type: "control_request", request_id: `stop-${++requests}`, request: { subtype: "interrupt" } });
		},
		forget() {
			end();
			forget();
		},
		stop: end,
	};
}
