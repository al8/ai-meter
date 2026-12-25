import { readFile, stat } from "node:fs/promises";
import { homedir } from "node:os";
import { join } from "node:path";

/** AiMeter's limits file. docs/limits-file.md describes it. */
export type LimitsFile = {
	version: 1;
	menu_bar: { text: string; source: string | null; group: string | null; window_minutes: number | null };
	mac: { thermal_pressure: string; memory_pressure: string };
	sources: Source[];
};

export type Source = {
	id: string;
	name: string;
	status: "ok" | "loading" | "error" | "off" | "not_set_up";
	error: { message: string; hint: string | null; last_good_at: number | null } | null;
	groups: Group[];
};

export type Group = { name: string; models: string[]; limits: Limit[] };

export type Limit = {
	label: string;
	window_minutes: number | null;
	remaining_percent: number;
	resets_at: number | null;
	pace: "not_started" | "on_pace" | "ahead" | "exhausted" | "unknown";
};

export type Snapshot =
	| { state: "ready"; data: LimitsFile }
	| { state: "not_running" | "wrong_version" | "unreadable" };

export const LIMITS_PATH = join(homedir(), "Library/Application Support/AiMeter/limits.json");

/** AiMeter touches the file every 30 seconds while it runs. */
const STALE_MS = 2 * 60 * 1000;

/** How many failed reads in a row to ride out before saying so. */
const MAX_FAILURES = 3;

/** Reads the limits file, opening it only when it has been touched since the last read. */
export class LimitsReader {
	readonly #path: string;
	#mtime: number | undefined;
	#last: Snapshot | undefined;
	#failures = 0;

	constructor(path = LIMITS_PATH) {
		this.#path = path;
	}

	async read(now = Date.now()): Promise<Snapshot> {
		try {
			const { mtimeMs } = await stat(this.#path);
			if (now - mtimeMs > STALE_MS) {
				this.#failures = 0;
				return { state: "not_running" };
			}
			if (this.#last === undefined || mtimeMs !== this.#mtime) {
				this.#last = parse(await readFile(this.#path, "utf8"));
				this.#mtime = mtimeMs;
			}
			this.#failures = 0;
			return this.#last;
		} catch (e) {
			if ((e as NodeJS.ErrnoException).code === "ENOENT") {
				this.#failures = 0;
				return { state: "not_running" };
			}
			this.#failures++;
			return this.#last !== undefined && this.#failures < MAX_FAILURES ? this.#last : { state: "unreadable" };
		}
	}
}

/** Throws if the text isn't a limits file. A version this plugin doesn't know is reported, not guessed at. */
export function parse(text: string): Snapshot {
	const data = JSON.parse(text);
	if (typeof data?.version !== "number") throw new Error("No version");
	if (data.version !== 1) return { state: "wrong_version" };
	if (!Array.isArray(data.sources) || typeof data.menu_bar?.text !== "string") throw new Error("Not a limits file");
	return { state: "ready", data };
}
