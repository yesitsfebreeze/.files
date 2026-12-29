// The actions of Shard's `desktop` project as an MCP server of their own, and nothing else of Shard.
// What is added to that project is here at the next start, without a change to the sphere.
//
// This laptop's own hub lists the actions, in milliseconds. They run through the main hub, because its
// calls are what the graph on the background shows; without it, through the own one. That choice is made
// once: a call is never tried on both, it could run twice.
import { spawn } from "node:child_process";
import { homedir } from "node:os";
import { join } from "node:path";
import { createInterface } from "node:readline";

const PROJECT = "desktop";
const HUB = process.env.SHARD_HUB_URL ?? "https://shard.taild2c9f4.ts.net/mcp";
const MACHINE = process.env.SHARD_MACHINE ?? "omarchy";
/** A connection to one hub. */
function hub(args) {
	const child = spawn("shard", ["mcp", ...args], { cwd: join(homedir(), ".local/lib/omarchy-desktop/root"), stdio: ["pipe", "pipe", "ignore"] });
	const asked = new Map();
	let last = 0;
	let ended = false;
	const gone = () => {
		ended = true;
		for (const { reject } of asked.values()) reject(new Error("Shard ended the connection; whether the action ran is not known"));
		asked.clear();
	};
	child.on("error", gone);
	child.on("close", gone);
	child.stdin.on("error", () => {});
	createInterface({ input: child.stdout }).on("line", (line) => {
		let said;
		try {
			said = JSON.parse(line);
		} catch {
			return;
		}
		const waits = asked.get(said.id);
		asked.delete(said.id);
		if (said.error) waits?.reject(new Error(said.error.message));
		else waits?.resolve(said.result);
	});
	const write = (message) => child.stdin.write(`${JSON.stringify({ jsonrpc: "2.0", ...message })}\n`);
	return {
		tell: (method) => write({ method }),
		ask: (method, params) => new Promise((resolve, reject) => {
			if (ended) return reject(new Error("Shard is not connected"));
			asked.set(++last, { resolve, reject });
			write({ id: last, method, params });
		}),
		close: () => child.kill(),
	};
}

const words = (result) => (result.content ?? []).filter((block) => block.type === "text").map((block) => block.text);

/** Waits at most `ms` for the hub's first answer. */
async function open(link, ms) {
	let timer;
	try {
		await Promise.race([
			link.ask("initialize", { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "sphere", version: "1" } }),
			new Promise((_, reject) => { timer = setTimeout(() => reject(new Error("no answer in time")), ms); }),
		]);
		link.tell("notifications/initialized");
		return link;
	} catch (error) {
		link.close();
		throw error;
	} finally {
		clearTimeout(timer);
	}
}

const list = async (link, args) => {
	const result = await link.ask("tools/call", { name: "list", arguments: { project: PROJECT, ...args } });
	if (result.isError) throw new Error(words(result).join(" "));
	return JSON.parse(words(result)[0]);
};

const own = open(hub(["--publication", PROJECT]), 8000).catch((error) => { throw new Error(`Shard on this laptop is not reachable: ${error.message}`); });
const main = open(hub(["--hub-url", HUB]), 2500).catch(() => undefined);

const tools = own.then(async (link) => {
	const found = await list(link, { action: "tools" });
	const ids = (Array.isArray(found) ? found : (found.tools ?? found.results)).map((tool) => (typeof tool === "string" ? tool : tool.id));
	return Promise.all(ids.filter((id) => id.startsWith(`${PROJECT}__`)).map(async (id) => {
		const { description, inputSchema, annotations } = await list(link, { action: "tool", id, compact: true });
		return { name: id.slice(PROJECT.length + 2), description, inputSchema, annotations };
	}));
});
tools.catch((error) => process.stderr.write(`${error.message}\n`));

const answers = {
	initialize: ({ protocolVersion }) => ({ protocolVersion, capabilities: { tools: {} }, serverInfo: { name: "sphere-desktop", version: "1.0.0" } }),
	ping: () => ({}),
	"tools/list": async () => ({ tools: await tools }),
	async "tools/call"({ name, arguments: args = {} }) {
		if (!(await tools).some((tool) => tool.name === name)) throw new Error(`Unknown tool: ${name}`);
		const far = await main;
		const result = await (far ?? (await own)).ask("tools/call", { name: `${far ? `${MACHINE}__` : ""}${PROJECT}__${PROJECT}__${name}`, arguments: args });
		// The first call also brings the project's orientation, which is for agents that work on it.
		const content = (result.content ?? []).filter((block) => !block.text?.startsWith("[orientation]"));
		return { content, isError: Boolean(result.isError) };
	},
};

createInterface({ input: process.stdin })
	.on("line", async (line) => {
		const { id, method, params } = JSON.parse(line);
		if (id === undefined) return;
		const reply = (rest) => process.stdout.write(`${JSON.stringify({ jsonrpc: "2.0", id, ...rest })}\n`);
		try {
			if (!answers[method]) return reply({ error: { code: -32601, message: `Unknown method: ${method}` } });
			reply({ result: await answers[method](params ?? {}) });
		} catch (error) {
			if (method === "tools/call") reply({ result: { content: [{ type: "text", text: error.message }], isError: true } });
			else reply({ error: { code: -32000, message: error.message } });
		}
	})
	.on("close", async () => {
		for (const link of await Promise.allSettled([own, main])) link.value?.close();
		process.exit(0);
	});
