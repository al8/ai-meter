import assert from "node:assert/strict";
import { test } from "node:test";

import { type Limit, type LimitsFile, parse, type Snapshot } from "../src/limits.ts";
import { renderInfobar } from "../src/render.ts";
import { COLORS, duration, infobarView, limitColor, limitOptions, menuBarView, shortWindow, sourceView, timeLeft } from "../src/view.ts";
import { example, EXAMPLE_NOW as NOW } from "./example.ts";

function ready(change: (f: LimitsFile) => void = () => {}): Snapshot {
	const data = JSON.parse(example) as LimitsFile;
	change(data);
	return { state: "ready", data };
}
const limit = (l: Partial<Limit>): Limit => ({ label: "5-hour", window_minutes: 300, remaining_percent: 80, resets_at: NOW / 1000 + 600, pace: "on_pace", ...l });

test("a key with nothing picked shows every limit in the first group", () => {
	const v = sourceView(ready(), "claude", "Claude Code", {}, NOW);
	assert.equal(v.kind, "limits");
	assert.deepEqual(v.kind === "limits" && v.rows, [
		{ label: "5h", value: "0%", percent: 0, color: COLORS.red },
		{ label: "Wk", value: "64%", percent: 64, color: COLORS.green },
	]);
});

test("the bottom line takes turns, and nothing else changes", () => {
	const frames = (id: string, settings = {}) =>
		[0, 1, 2].map((frame) => {
			const v = sourceView(ready(), id, "", settings, NOW, frame);
			assert.ok(v.kind === "limits");
			return v;
		});
	const two = frames("claude");
	assert.deepEqual(two.map((v) => v.footer), ["5h · 20m", "Wk · 2d 23h", "5h · 20m"]);
	assert.deepEqual(two[1]!.rows, two[0]!.rows);

	const one = frames("claude", { group: "Plan", window: 300 });
	assert.equal(one[0]!.footer, "5h · 20m");
	assert.match(one[1]!.footer, /\d:\d\d/);
	assert.equal(one[2]!.footer, one[0]!.footer);

	assert.deepEqual(frames("codex").map((v) => v.footer), ["1h old", "1h old", "1h old"]);
});

test("a limit with no reset time has nothing to swap, and three limits leave no room", () => {
	const fresh = ready((f) => {
		f.sources[1]!.groups[0]!.limits = [limit({ remaining_percent: 100, resets_at: null, pace: "not_started" })];
	});
	const footer = (s: Snapshot, frame: number) => {
		const v = sourceView(s, "claude", "", {}, NOW, frame);
		return v.kind === "limits" && v.footer;
	};
	assert.deepEqual([footer(fresh, 0), footer(fresh, 1)], ["5h · unused", "5h · unused"]);
	const three = ready((f) => f.sources[1]!.groups[0]!.limits.push(limit({ label: "30-day", window_minutes: 43200 })));
	assert.equal(footer(three, 0), "");
});

test("one picked limit shows its reset time, and percentages round down", () => {
	const v = sourceView(ready(), "antigravity", "Antigravity", { group: "Gemini", window: 300 }, NOW);
	assert.ok(v.kind === "limits");
	assert.equal(v.title, "Antigravity");
	assert.equal(v.rows[0]?.value, "57%");
	assert.equal(v.footer, "5h · 1h 20m");
});

test("only Antigravity's later groups are named", () => {
	const title = (group?: string) => sourceView(ready(), "antigravity", "Antigravity", { group }, NOW).title;
	assert.equal(title(), "Antigravity");
	assert.equal(title("Claude/GPT"), "AG Claude/GPT");
});

test("a failing source is dimmed and says how old its numbers are", () => {
	const v = sourceView(ready(), "codex", "Codex", {}, NOW);
	assert.ok(v.kind === "limits");
	assert.equal(v.dimmed, true);
	assert.equal(v.footer, "1h old");
	assert.equal(v.rows[0]?.label, "30d");
});

test("a group that has gone asks for another, except while the source is failing", () => {
	const gone = { group: "Old", window: 300 };
	const ok = sourceView(ready(), "claude", "Claude Code", gone, NOW);
	assert.deepEqual(ok.kind === "message" && ok.lines, ["Limit gone.", "Pick another"]);
	const failing = sourceView(ready(), "codex", "Codex", gone, NOW);
	assert.equal(failing.kind === "message" && failing.big, "?");
});

test("Codex keys follow a change of plan, whatever was picked", () => {
	const free = ready();
	const paid = ready((f) => {
		const codex = f.sources.find((s) => s.id === "codex")!;
		Object.assign(codex, { status: "ok", error: null });
		codex.groups[0]!.limits = [limit({ remaining_percent: 72 }), limit({ label: "Weekly", window_minutes: 10080, remaining_percent: 91 })];
		f.menu_bar = { text: "72%", source: "codex", group: "Plan", window_minutes: 300 };
	});
	const rows = (snapshot: Snapshot, settings = {}) => {
		const v = sourceView(snapshot, "codex", "Codex", settings, NOW);
		return v.kind === "limits" && v.rows.map((r) => [r.label, r.value, r.color]);
	};
	const month = [["30d", "89%", COLORS.blue]];
	const both = [["5h", "72%", COLORS.blue], ["Wk", "91%", COLORS.green]];
	assert.deepEqual(rows(free), month);
	assert.deepEqual(rows(paid), both);
	assert.deepEqual(rows(paid, { group: "Plan", window: 43200 }), both);
	assert.deepEqual(rows(paid, { group: "Plan", window: 10080 }), [both[1]]);
	assert.deepEqual(rows(free, { group: "Plan", window: 10080 }), month);
	assert.deepEqual(limitOptions(paid, "codex").map((o) => o.label), ["All limits", "5-hour", "Weekly"]);
	const bar = menuBarView(paid);
	assert.deepEqual(bar.kind === "menuBar" && [bar.title, bar.value, bar.color], ["Codex", "72%", COLORS.blue]);
});

test("off, not set up and loading have their own messages", () => {
	for (const [status, expected] of [["off", "Off in"], ["not_set_up", "Not set up"], ["loading", undefined]] as const) {
		const v = sourceView(ready((f) => Object.assign(f.sources[1]!, { status, groups: [] })), "claude", "Claude Code", {}, NOW);
		assert.ok(v.kind === "message");
		assert.equal(v.lines[0], expected);
	}
});

test("no numbers are shown when AiMeter isn't running or its version is unknown", () => {
	for (const state of ["not_running", "wrong_version", "unreadable"] as const) {
		assert.equal(sourceView({ state }, "claude", "Claude Code", {}, NOW).kind, "message");
		assert.equal(menuBarView({ state }).kind, "message");
	}
});

test("the menu bar key shows its limit and the Mac's pressure", () => {
	assert.deepEqual(menuBarView(ready()), {
		kind: "menuBar",
		title: "Claude Code",
		value: "0%",
		color: COLORS.red,
		dimmed: false,
		thermal: { word: "Moderate", color: COLORS.amber },
		memory: { word: "Normal", color: COLORS.green },
	});
});

test("the menu bar key shows pressure without a limit, and survives a level it doesn't know", () => {
	const v = menuBarView(
		ready((f) => {
			f.menu_bar = { text: "–", source: null, group: null, window_minutes: null };
			f.mac = { thermal_pressure: "new", memory_pressure: "critical" };
		}),
	);
	assert.ok(v.kind === "menuBar");
	assert.deepEqual([v.title, v.value, v.thermal.word, v.memory.color], ["AiMeter", "–", "–", COLORS.red]);
});

test("a menu bar limit that couldn't be refreshed is dimmed", () => {
	const failing = ready((f) => {
		f.menu_bar = { text: "89%", source: "codex", group: "Plan", window_minutes: 43200 };
	});
	const v = menuBarView(failing);
	assert.ok(v.kind === "menuBar");
	assert.deepEqual([v.value, v.dimmed], ["89%", true]);
});

test("colours follow AiMeter's panel", () => {
	assert.equal(limitColor(limit({ pace: "exhausted", remaining_percent: 0 }), true), COLORS.red);
	assert.equal(limitColor(limit({ remaining_percent: 19.9 }), true), COLORS.red);
	assert.equal(limitColor(limit({ remaining_percent: 20 }), true), COLORS.amber);
	assert.equal(limitColor(limit({ pace: "ahead", remaining_percent: 90 }), true), COLORS.amber);
	assert.equal(limitColor(limit({ remaining_percent: 50 }), true), COLORS.blue);
	assert.equal(limitColor(limit({ window_minutes: 10080 }), false), COLORS.green);
	const codex = sourceView(ready(), "codex", "Codex", {}, NOW);
	assert.equal(codex.kind === "limits" && codex.rows[0]?.color, COLORS.blue, "a lone 30-day limit is its source's shortest");
});

test("times and windows are short enough for a key", () => {
	assert.deepEqual([-5, 59, 60, 3600, 5400, 86400, 90000].map(duration), ["<1m", "<1m", "1m", "1h", "1h 30m", "1d", "1d 1h"]);
	assert.equal(timeLeft(limit({ resets_at: null, pace: "not_started" }), NOW), "unused");
	assert.equal(timeLeft(limit({ resets_at: null, pace: "exhausted" }), NOW), "used up");
	assert.deepEqual([300, 10080, 43200, 90].map((window_minutes) => shortWindow(limit({ window_minutes }))), ["5h", "Wk", "30d", "90m"]);
	assert.equal(shortWindow(limit({ window_minutes: null, label: "Something long" })), "Somet…");
});

test("the settings list offers each limit, naming groups only when there are several", () => {
	assert.deepEqual(limitOptions(ready(), "claude").map((o) => o.label), ["All limits", "5-hour", "Weekly"]);
	assert.deepEqual(limitOptions(ready(), "codex").map((o) => o.label), ["30-day"]);
	assert.equal(limitOptions(ready(), "antigravity")[3]?.label, "Claude/GPT: All limits");
	assert.deepEqual(limitOptions({ state: "not_running" }, "claude"), []);
});

test("an unknown version is reported and nonsense is refused", () => {
	assert.equal(parse(example.replace('"version": 1', '"version": 2')).state, "wrong_version");
	assert.throws(() => parse("{}"));
	assert.throws(() => parse(example.slice(0, 100)));
});

test("the infobar's date takes turns with each AI's shortest limit, if it's under a day and in use", () => {
	const turns = (snapshot: Snapshot) =>
		[0, 1, 2, 3].map((i) => infobarView(snapshot, {}, NOW, i).left).map((l) => (l.color ? `${l.top} ${l.bottom}` : "date"));
	// Codex has only a 30-day limit here.
	assert.deepEqual(turns(ready()), ["date", "Antigravity 5h 57%", "Claude 5h 0%", "date"]);
	const unused = ready((f) => (f.sources.find((s) => s.id === "claude")!.groups[0]!.limits[0]!.remaining_percent = 100));
	assert.deepEqual(turns(unused), ["date", "Antigravity 5h 57%", "date", "Antigravity 5h 57%"]);
});

test("the infobar tells the time either way, with or without AiMeter", () => {
	const time = (hour: number, hour24: boolean) => {
		const v = infobarView({ state: "not_running" }, { hour24 }, new Date(2026, 11, 29, hour, 5).getTime(), 3);
		assert.equal(v.thermal, undefined);
		assert.equal(v.left.color, undefined);
		return `${v.time}${v.period}`;
	};
	assert.deepEqual([0, 9, 12, 23].map((h) => time(h, false)), ["12:05AM", "9:05AM", "12:05PM", "11:05PM"]);
	assert.deepEqual([0, 9, 12, 23].map((h) => time(h, true)), ["00:05", "09:05", "12:05", "23:05"]);
});

test("the infobar's edges carry the pressure colours, on either background", () => {
	const hot = ready((f) => (f.mac = { thermal_pressure: "moderate", memory_pressure: "critical" }));
	for (const background of ["black", "white"] as const) {
		const svg = renderInfobar(infobarView(hot, { background }, NOW));
		assert.match(svg, new RegExp(`<rect x="0" y="0" width="\\d+" height="50" fill="${COLORS.amber}"/>`));
		assert.match(svg, new RegExp(`<rect x="2\\d\\d" y="0" width="\\d+" height="50" fill="${COLORS.red}"/>`));
	}
});
