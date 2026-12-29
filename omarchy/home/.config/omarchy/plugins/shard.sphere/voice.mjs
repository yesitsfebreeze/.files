// Microphone to text. The phrase detection and the way Superwhisper is asked come from sshard's lib/voice.ts.
import { execFile, spawn } from "node:child_process";
import { mkdtemp, rm, writeFile } from "node:fs/promises";
import { connect } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { promisify } from "node:util";

const run = promisify(execFile);
const rate = 16_000;
const frameMs = 20;
const frameBytes = (rate * 2 * frameMs) / 1000; // signed 16-bit mono PCM
const silence = -90; // dBFS
const margin = (level) => Math.min(6, -0.4 * level);

/** Tells how loud a frame is, whether it stands out from the background noise, and whether that noise is high. */
function noiseGate() {
	const second = 1000 / frameMs;
	const recent = [];
	let floor = silence;
	let measured = false;
	return (frame) => {
		let power = 0;
		for (let i = 0; i < frame.length; i += 2) power += frame.readInt16LE(i) ** 2;
		const level = Math.max(silence, 10 * Math.log10(power / (frame.length / 2) / 32768 ** 2));
		const least = () => Math.max(-42, floor + margin(floor));
		recent.push(level);
		if (recent.length > second) recent.shift();
		if (recent.length === second) {
			const sorted = recent.toSorted((a, b) => a - b);
			const [low, middle, high] = [0.1, 0.5, 0.9].map((part) => sorted[second * part]);
			if (!measured) floor = low;
			else if (high - low < 3 && middle >= least()) floor = middle;
			measured = true;
		}
		const loud = level >= least() && (measured || level < -15);
		if (measured && !loud) floor += 0.03 * (level - floor);
		return { level, loud, noisy: least() > -42 };
	};
}

/** Cuts a continuous feed into phrases. `flush` ends the one being said now. */
export function segmentSpeech({ phrase, started = () => {}, level: loudness = () => {}, pauseMs = 700 }) {
	const pause = Math.round(pauseMs / frameMs);
	const hear = noiseGate();
	let tail = Buffer.alloc(0);
	let preroll = [];
	let speech = [];
	let marks = [];
	let loudRun = 0;
	let quietRun = 0;
	let peak = silence;
	const end = () => {
		// 200 ms of the pause stay, so the last sound is not clipped.
		const pcm = Buffer.concat(quietRun >= pause ? speech.slice(0, 10 - pause) : speech);
		speech = [];
		loudRun = quietRun = 0;
		phrase(pcm);
	};
	return {
		feed(chunk) {
			const bytes = Buffer.concat([tail, chunk]);
			for (let offset = 0; offset + frameBytes <= bytes.length; offset += frameBytes) {
				const frame = bytes.subarray(offset, offset + frameBytes);
				const { level, loud, noisy } = hear(frame);
				loudness(level);
				if (!speech.length) {
					preroll.push(frame);
					if (preroll.length > 12) preroll.shift();
					loudRun = loud ? loudRun + 1 : 0;
					marks = [...marks.slice(-11), loud];
					// Over noise only the peaks of the syllables stand out, so there they need not follow each other.
					if (loudRun < 5 && !(noisy && marks.filter(Boolean).length >= 6)) continue;
					speech = preroll;
					preroll = [];
					marks = [];
					peak = level;
					started();
				} else {
					speech.push(frame);
					peak = Math.max(peak, level);
					quietRun = loud || peak - level < margin(level) ? 0 : quietRun + 1;
				}
				if (quietRun >= pause || speech.length >= 1500) end();
			}
			tail = bytes.subarray(bytes.length - (bytes.length % frameBytes));
		},
		flush: () => speech.length && end(),
	};
}

function wav(pcm) {
	const header = Buffer.alloc(44);
	header.write("RIFF", 0);
	header.writeUInt32LE(pcm.length + 36, 4);
	header.write("WAVEfmt ", 8);
	header.writeUInt32LE(16, 16);
	header.writeUInt16LE(1, 20);
	header.writeUInt16LE(1, 22);
	header.writeUInt32LE(rate, 24);
	header.writeUInt32LE(rate * 2, 28);
	header.writeUInt16LE(2, 32);
	header.writeUInt16LE(16, 34);
	header.write("data", 36);
	header.writeUInt32LE(pcm.length, 40);
	return Buffer.concat([header, pcm]);
}

/** One question to Superwhisper's control socket. */
export function whisper(command) {
	return new Promise((resolve, reject) => {
		const socket = connect(join(process.env.XDG_RUNTIME_DIR ?? "", "superwhisper", "control.sock"));
		let answer = "";
		socket.setTimeout(5000, () => socket.destroy(new Error("Superwhisper does not answer")));
		socket.on("error", reject);
		socket.on("connect", () => socket.write(`${JSON.stringify({ version: 1, command })}\n`));
		socket.on("data", (chunk) => {
			answer += chunk;
			if (!answer.endsWith("\n")) return;
			socket.end();
			try {
				resolve(JSON.parse(answer));
			} catch (error) {
				reject(error);
			}
		});
	});
}

/** The words in a recording. Without --insert, Superwhisper types nothing anywhere. */
export async function transcript(pcm) {
	const dir = await mkdtemp(join(process.env.XDG_RUNTIME_DIR ?? tmpdir(), "sphere-"));
	try {
		const file = join(dir, "phrase.wav");
		await writeFile(file, wav(pcm), { mode: 0o600 });
		const { stdout } = await run("superwhisper", ["transcribe", file], { timeout: 15_000 });
		const { ok, session_id: id } = JSON.parse(stdout);
		if (!ok || !Number.isSafeInteger(id)) throw new Error("Superwhisper did not accept the recording");
		for (const deadline = Date.now() + 60_000; Date.now() < deadline; ) {
			const { last } = await whisper("status");
			if (last?.session_id === id) return last.text?.trim() ?? "";
			await new Promise((next) => setTimeout(next, 120));
		}
		throw new Error("Superwhisper took too long");
	} finally {
		await rm(dir, { recursive: true, force: true });
	}
}

/** Starts the microphone Superwhisper uses. */
export async function microphone(data, failed) {
	const { effectiveDevice } = await whisper("audio_get").catch(() => ({}));
	const device = effectiveDevice ? [`--device=${effectiveDevice}`] : [];
	const child = spawn("parec", ["--raw", "--format=s16le", `--rate=${rate}`, "--channels=1", "--latency-msec=40", ...device], { stdio: ["ignore", "pipe", "pipe"] });
	let problem = "";
	let stopped = false;
	child.stdout.on("data", (chunk) => stopped || data(chunk));
	child.stderr.on("data", (chunk) => { problem = (problem + chunk).slice(-500); });
	child.on("error", (error) => stopped || failed(error));
	child.on("close", () => stopped || failed(new Error(problem.trim() || "The microphone stopped")));
	return () => {
		stopped = true;
		child.kill();
	};
}
