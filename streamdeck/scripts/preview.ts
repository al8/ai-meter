/** Shows keys in a browser, drawn by the plugin's own code. Run it with `npm run preview`. */
import { createServer } from "node:http";

import { type LimitsFile, LimitsReader, type Snapshot } from "../src/limits.ts";
import { render } from "../src/render.ts";
import { type KeyView, type LimitSettings, menuBarView, sourceView } from "../src/view.ts";
import { example, EXAMPLE_NOW } from "../test/example.ts";

const PORT = 4173;

/** As on a real Stream Deck: see TICK_MS in actions.ts. */
const SWAP_MS = 4_000;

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
	#lost { color: #ff9f0a; }
</style>
<h1>AiMeter keys <small id="lost" hidden>Preview stopped, or there's an error in the terminal</small></h1>
<label><input type="checkbox" id="real"> Real size</label>
<h2>Your limits now</h2><div class="keys" id="live"></div>
<h2>Examples</h2><div class="keys" id="examples"></div>
<script>
	const size = () => document.body.style.setProperty("--size", real.checked ? "72px" : "144px");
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
		response.end(JSON.stringify({ live: draw(await live()), examples: draw(examples) }));
	} else {
		response.setHeader("content-type", "text/html");
		response.end(page);
	}
}).listen(PORT, "127.0.0.1", () => console.log(`Keys are at http://localhost:${PORT}`));
