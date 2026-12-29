// Between the sphere (one JSON object per line on stdin and stdout), the microphone and the assistant.
import { createInterface } from "node:readline";
import { assistant } from "./assistant.mjs";
import { microphone, segmentSpeech, transcript } from "./voice.mjs";

const emit = (message) => process.stdout.write(`${JSON.stringify(message)}\n`);
const helper = assistant({ emit });
const REST = Number(process.env.SPHERE_REST_MS ?? 180_000);

let feed;
let stopMic;
let wanted = false; // the microphone
let starts = 0;
let turn = 0; // grows when what was said before no longer counts
let queue = Promise.resolve();
let rest;

const fail = (error) => {
	mic(false);
	emit({ type: "mic", on: false, text: error.message });
};

async function mic(on) {
	if (on === wanted) return;
	wanted = on;
	if (!on) {
		stopMic?.();
		stopMic = feed = undefined;
		return emit({ type: "mic", on: false });
	}
	const mine = ++starts;
	let shown = 0;
	let loudest = -90;
	const segments = segmentSpeech({
		started: () => emit({ type: "hearing" }),
		level(level) {
			loudest = Math.max(loudest, level);
			if (++shown % 3) return;
			emit({ type: "level", value: Math.round(Math.min(1, Math.max(0, (loudest + 50) / 35)) * 100) / 100 });
			loudest = -90;
		},
		phrase(pcm) {
			const said = turn;
			emit({ type: "transcribing" });
			queue = queue.then(async () => {
				if (said !== turn) return;
				const text = await transcript(pcm);
				if (said === turn) emit({ type: "heard", text });
			}).catch((error) => said === turn && emit({ type: "heard", text: "", problem: error.message }));
		},
	});
	const stop = await microphone(segments.feed, fail);
	// Closed, or closed and opened again, while it started.
	if (!wanted || mine !== starts) return stop();
	stopMic = stop;
	feed = segments;
	emit({ type: "mic", on: true });
}

const actions = {
	open() {
		clearTimeout(rest);
		helper.start();
		mic(true);
	},
	mic: ({ on }) => mic(on),
	/** Answers `flushed` when everything said so far is written down. */
	flush({ id }) {
		feed?.flush();
		queue = queue.then(() => emit({ type: "flushed", id }));
	},
	drop() {
		turn++;
	},
	close() {
		mic(false);
		sleep();
	},
	ask: ({ text }) => helper.ask(text),
	settle: ({ id, yes }) => helper.settle(id, yes),
	interrupt: () => helper.interrupt(),
	forget: () => helper.forget(),
};

/** Ends this process, and the assistant with it, once nobody needs it. The next one continues the conversation. */
function sleep() {
	clearTimeout(rest);
	rest = setTimeout(() => {
		if (helper.busy()) return sleep();
		helper.stop();
		process.exit(0);
	}, REST);
}

createInterface({ input: process.stdin })
	.on("line", (line) => {
		const { type, ...rest } = JSON.parse(line);
		actions[type]?.(rest);
	})
	.on("close", () => {
		mic(false);
		helper.stop();
		process.exit(0);
	});
