/** Shows keys in a browser, drawn by the plugin's own code. Run it with `npm run preview`. */
import { createServer } from "node:http";

import { type LimitsFile, LimitsReader, type Snapshot } from "../src/limits.ts";
import { render, renderInfobar } from "../src/render.ts";
import { infobarView, type InfobarSettings, type KeyView, type LimitSettings, menuBarView, sourceView } from "../src/view.ts";
import { example, EXAMPLE_NOW } from "../test/example.ts";

const PORT = 4173;

/** As on a real Stream Deck: see KEY_TICKS and INFOBAR_TICKS in actions.ts. */
const SWAP_MS = 4_000;
const INFOBAR_SWAP_MS = 2_000;

type Preview = { name: string; view: (frame: number) => KeyView };

function file(change: (f: LimitsFile) => void = () => {}): Snapshot {
	const data = JSON.parse(example) as LimitsFile;
	change(data);
	return { state: "ready", data };
}

const claude = (f: LimitsFile) => f.sources.find((s) => s.id === "claude")!;

const healthy = file((f) => {
	f.menu_bar.text = "78%";
	Object.assign(claude(f).groups[0]!.limits[0]!, { remaining_percent: 78, pace: "on_pace" });
	Object.assign(f.sources.find((s) => s.id === "codex")!, { status: "ok", error: null });
});

const codexPaid = file((f) => {
	const codex = f.sources.find((s) => s.id === "codex")!;
	Object.assign(codex, { status: "ok", error: null });
	codex.groups[0]!.limits = structuredClone(claude(f).groups[0]!.limits);
	Object.assign(codex.groups[0]!.limits[0]!, { remaining_percent: 72, pace: "on_pace" });
});

const status = (status: string) => file((f) => Object.assign(claude(f), { status, groups: [] }));

const key = (name: string, snapshot: Snapshot, id = "claude", settings: LimitSettings = {}): Preview => ({
	name,
	view: (frame) => sourceView(snapshot, id, { claude: "Claude Code", codex: "Codex" }[id] ?? "Antigravity", settings, EXAMPLE_NOW, frame),
});

const menuBar = (name: string, snapshot: Snapshot): Preview => ({ name, view: () => menuBarView(snapshot) });

const examples: Preview[] = [
	key("All limits", healthy),
	key("One limit", healthy, "claude", { group: "Plan", window: 300 }),
	key("Codex Free", healthy, "codex"),
	key("Codex paid", codexPaid, "codex"),
	key("Plan changed, 30-day picked", codexPaid, "codex", { group: "Plan", window: 43200 }),
	key("Gemini", healthy, "antigravity"),
	key("Claude/GPT, unused", healthy, "antigravity", { group: "Claude/GPT", window: "all" }),
	key("One used up", file()),
	key("Used up", file(), "claude", { group: "Plan", window: 300 }),
	key("Refresh failed", file(), "codex"),
	key("Failed, no reading", status("error")),
	menuBar("Menu bar", healthy),
	menuBar("Menu bar, hot", file((f) => (f.mac = { thermal_pressure: "trapping", memory_pressure: "critical" }))),
	menuBar("Menu bar, old reading", file((f) => (f.menu_bar = { text: "89%", source: "codex", group: "Plan", window_minutes: 43200 }))),
	menuBar("Menu bar, no limit", file((f) => (f.menu_bar = { text: "–", source: null, group: null, window_minutes: null }))),
	key("Loading", status("loading")),
	key("Turned off", status("off")),
	key("Not set up", status("not_set_up")),
	key("Group gone", healthy, "claude", { group: "Old", window: 300 }),
	key("AiMeter closed", { state: "not_running" }),
	key("Newer file version", { state: "wrong_version" }),
	key("Bad file", { state: "unreadable" }),
];

type BarPreview = { name: string; svg: (frame: number) => string };

const bar = (name: string, snapshot: Snapshot, settings: InfobarSettings = {}, now = EXAMPLE_NOW, turn?: number): BarPreview => ({
	name,
	svg: (frame) => renderInfobar(infobarView(snapshot, settings, now, turn ?? frame)),
});

const LATE = new Date(2026, 11, 30, 0, 59).getTime(); // A Wednesday: the longest day name, and a wide time.
const pressure = (thermal_pressure: string, memory_pressure: string) => file((f) => (f.mac = { thermal_pressure, memory_pressure }));
const calm = pressure("nominal", "normal");

const oldReading = file((f) => (claude(f).status = "error"));
const unused = file((f) => f.sources.forEach((s) => s.groups.forEach((g) => g.limits.forEach((l) => (l.remaining_percent = 100)))));

const bars: BarPreview[] = [
	bar("Black, 12-hour", calm, {}, LATE),
	bar("White, 12-hour", calm, { background: "white" }, LATE),
	bar("Black, 24-hour", calm, { hour24: true }, LATE),
	bar("White, 24-hour", calm, { background: "white", hour24: true }, LATE),
	bar("Date", calm, {}, LATE, 0),
	bar("A limit", calm, {}, LATE, 1),
	bar("Moderate, Warning", pressure("moderate", "warning"), {}, LATE, 0),
	bar("Trapping, Critical", pressure("trapping", "critical"), {}, LATE, 0),
	bar("Moderate, Warning, white", pressure("moderate", "warning"), { background: "white" }, LATE, 2),
	bar("Trapping, Critical, white", pressure("trapping", "critical"), { background: "white" }, LATE, 1),
	bar("Old reading", oldReading, {}, LATE, 2),
	bar("Nothing used", unused, {}, LATE),
	bar("AiMeter closed", { state: "not_running" }, {}, LATE),
];

const drawBars = (previews: BarPreview[]) => previews.map(({ name, svg }) => ({ name, svg: svg(Math.floor(Date.now() / INFOBAR_SWAP_MS)) }));

async function liveBars(): Promise<BarPreview[]> {
	const snapshot = await reader.read();
	return [
		bar("Black", snapshot, {}, Date.now()),
		bar("White, 24-hour", snapshot, { background: "white", hour24: true }, Date.now()),
	];
}

const reader = new LimitsReader(process.env.AIMETER_LIMITS_FILE);

async function live(): Promise<Preview[]> {
	const snapshot = await reader.read();
	const now = Date.now();
	const menuBarKey: Preview = { name: "Menu bar", view: () => menuBarView(snapshot) };
	if (snapshot.state !== "ready") return [menuBarKey];
	const keys = snapshot.data.sources.flatMap((s) =>
		(s.groups.length ? s.groups.map((g) => g.name) : [undefined]).map((group): Preview => ({
			name: group && s.groups.length > 1 ? `${s.name}, ${group}` : s.name,
			view: (frame) => sourceView(snapshot, s.id, s.name, group ? { group, window: "all" } : {}, now, frame),
		})),
	);
	return [...keys, menuBarKey];
}

const draw = (previews: Preview[]) => previews.map(({ name, view }) => ({ name, svg: render(view(Math.floor(Date.now() / SWAP_MS))) }));

const page = `<!doctype html>
<html lang="en">
<meta charset="utf-8">
<title>AiMeter keys</title>
<style>
	body { margin: 24px; background: #1c1c1f; color: #e5e5ea; font: 14px -apple-system, sans-serif; }
	h1 { font-size: 18px; } h2 { font-size: 14px; color: #a1a1a8; margin: 24px 0 10px; }
	.keys { display: flex; flex-wrap: wrap; gap: 18px 14px; }
	.keys div { width: var(--size); text-align: center; font-size: 11px; color: #a1a1a8; }
	img { display: block; width: var(--size); height: var(--size); border-radius: 12%; margin-bottom: 6px; }
	.bars div { width: var(--bar); }
	.bars img { width: 100%; height: auto; border-radius: 4px; }
	#lost { color: #ff9f0a; }
</style>
<h1>AiMeter keys <small id="lost" hidden>Preview stopped, or there's an error in the terminal</small></h1>
<label><input type="checkbox" id="real"> Real size</label>
<h2>Neo infobar now</h2><div class="keys bars" id="liveBars"></div>
<h2>Neo infobar examples</h2><div class="keys bars" id="bars"></div>
<h2>Your limits now</h2><div class="keys" id="live"></div>
<h2>Examples</h2><div class="keys" id="examples"></div>
<script>
	const size = () => {
		document.body.style.setProperty("--size", real.checked ? "72px" : "144px");
		document.body.style.setProperty("--bar", real.checked ? "116px" : "232px");
	};
	real.onchange = size;
	size();
	function show(id, keys) {
		const box = document.getElementById(id);
		while (box.children.length > keys.length) box.lastChild.remove();
		keys.forEach((key, i) => {
			let item = box.children[i];
			if (!item) {
				item = document.createElement("div");
				item.append(new Image(), document.createElement("span"));
				box.append(item);
			}
			const src = "data:image/svg+xml," + encodeURIComponent(key.svg);
			if (item.firstChild.src !== src) item.firstChild.src = src;
			item.firstChild.alt = "";
			item.lastChild.textContent = key.name;
		});
	}
	async function refresh() {
		try {
			const keys = await (await fetch("/keys.json")).json();
			show("live", keys.live);
			show("examples", keys.examples);
			show("liveBars", keys.liveBars);
			show("bars", keys.bars);
			lost.hidden = true;
		} catch { lost.hidden = false; }
	}
	refresh();
	setInterval(refresh, 500);
</script>
</html>`;

createServer(async (request, response) => {
	if (request.url === "/keys.json") {
		response.setHeader("content-type", "application/json");
		response.end(JSON.stringify({ live: draw(await live()), examples: draw(examples), liveBars: drawBars(await liveBars()), bars: drawBars(bars) }));
	} else {
		response.setHeader("content-type", "text/html");
		response.end(page);
	}
}).listen(PORT, "127.0.0.1", () => console.log(`Keys are at http://localhost:${PORT}`));
