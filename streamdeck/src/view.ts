import type { Group, Limit, LimitsFile, Snapshot, Source } from "./limits.ts";

/** What a user picked for a key. With nothing picked, a key shows every limit in the source's first group. */
export type LimitSettings = {
	group?: string;
	/** A limit's `window_minutes`, or "all" for every limit in the group. */
	window?: number | null | "all";
};

/** What a key shows, before it's drawn. */
export type KeyView =
	| { kind: "message"; title: string; big?: string; lines: string[] }
	| { kind: "limits"; title: string; rows: Row[]; footer: string; dimmed: boolean }
	| { kind: "menuBar"; title: string; value: string; color: string; dimmed: boolean; thermal: Level; memory: Level };

export type Row = { label: string; value: string; percent: number; color: string };

/** A pressure level: AiMeter's word for it, and its colour. */
export type Level = { word: string; color: string };

export const COLORS = { blue: "#3B82F6", green: "#30D158", amber: "#FF9F0A", red: "#FF453A", white: "#FFFFFF" };

/** The same words and colours as the panel's bubbles. */
const THERMAL: Record<string, Level> = {
	nominal: { word: "Nominal", color: COLORS.green },
	moderate: { word: "Moderate", color: COLORS.amber },
	heavy: { word: "Heavy", color: COLORS.red },
	trapping: { word: "Trapping", color: COLORS.red },
	sleeping: { word: "Sleeping", color: COLORS.red },
};
const MEMORY: Record<string, Level> = {
	normal: { word: "Normal", color: COLORS.green },
	warning: { word: "Warning", color: COLORS.amber },
	critical: { word: "Critical", color: COLORS.red },
};
const UNKNOWN: Level = { word: "–", color: COLORS.white };

/** More than this don't fit on a key. Limits are listed shortest window first. */
const MAX_ROWS = 3;

/** The view for a key that shows one source. `frame` counts up every few seconds, to take turns on the bottom line. */
export function sourceView(
	snapshot: Snapshot,
	sourceId: string,
	fallbackName: string,
	settings: LimitSettings,
	now: number,
	frame = 0,
): KeyView {
	if (snapshot.state !== "ready") return problemView(fallbackName, snapshot.state);

	const source = snapshot.data.sources.find((s) => s.id === sourceId);
	if (!source) return { kind: "message", title: fallbackName, lines: ["Not in", "AiMeter"] };

	switch (source.status) {
		case "off":
			return { kind: "message", title: source.name, lines: ["Off in", "AiMeter"] };
		case "not_set_up":
			return { kind: "message", title: source.name, lines: ["Not set up"] };
		case "loading":
			return { kind: "message", title: source.name, big: "…", lines: [] };
	}

	const group = settings.group === undefined ? source.groups[0] : source.groups.find((g) => g.name === settings.group);
	const window = settings.window ?? (settings.window === null ? null : "all");
	const picked = group?.limits.filter((l) => l.window_minutes === window) ?? [];
	// Changing plan replaces a source's windows, such as Codex's 30-day one with 5-hour and weekly ones.
	// The choice is kept in case its window comes back; until then the key shows what there is.
	const limits = picked.length > 0 ? picked : (group?.limits ?? []);
	if (!group || limits.length === 0) {
		// While a source is failing its limits can come back, so the user's choice still stands.
		if (source.status === "error") return { kind: "message", title: source.name, big: "?", lines: ["No reading"] };
		return { kind: "message", title: source.name, lines: group || settings.group === undefined ? ["No limits"] : ["Limit gone.", "Pick another"] };
	}
	return limitsView(source, group, limits, now, frame);
}

/** The view for a key that shows what AiMeter's menu bar does: one limit, and the Mac's thermal and memory pressure. */
export function menuBarView(snapshot: Snapshot): KeyView {
	if (snapshot.state !== "ready") return problemView("AiMeter", snapshot.state);
	const { mac, menu_bar } = snapshot.data;
	const pressure = {
		thermal: THERMAL[mac?.thermal_pressure] ?? UNKNOWN,
		memory: MEMORY[mac?.memory_pressure] ?? UNKNOWN,
	};
	const found = menuBarLimit(snapshot.data);
	if (!found) return { kind: "menuBar", title: "AiMeter", value: menu_bar.text, color: COLORS.white, dimmed: false, ...pressure };

	const { source, group, limit } = found;
	return {
		kind: "menuBar",
		title: keyTitle(source, group),
		value: menu_bar.text,
		color: limitColor(limit, limit === group.limits[0]),
		dimmed: source.status === "error",
		...pressure,
	};
}

function menuBarLimit({ menu_bar, sources }: LimitsFile) {
	const source = sources.find((s) => s.id === menu_bar.source);
	const group = source?.groups.find((g) => g.name === menu_bar.group);
	const limit = group?.limits.find((l) => l.window_minutes === menu_bar.window_minutes);
	return source && group && limit ? { source, group, limit } : undefined;
}

function limitsView(source: Source, group: Group, limits: Limit[], now: number, frame: number): KeyView {
	const failing = source.status === "error";

	const rows = limits.slice(0, MAX_ROWS).map((l): Row => ({
		label: shortWindow(l),
		value: `${Math.floor(l.remaining_percent)}%`,
		percent: l.remaining_percent,
		color: limitColor(l, l === group.limits[0]),
	}));

	const lines = failing ? [age(source, now)] : limits.map((l) => `${shortWindow(l)} · ${timeLeft(l, now)}`);
	// Two limits take turns. One says when it resets both ways: how long until then, and the time.
	if (!failing && limits.length === 1 && limits[0]!.resets_at !== null) lines.push(resetClock(limits[0]!.resets_at, now));
	// Three rows leave no room for a bottom line.
	const footer = rows.length < MAX_ROWS ? lines[frame % lines.length]! : "";
	return { kind: "limits", title: keyTitle(source, group), rows, footer, dimmed: failing };
}

/** Only the groups after the first are named, so that two Antigravity keys can be told apart. */
function keyTitle(source: Source, group: Group): string {
	return source.id === "antigravity" && group !== source.groups[0] ? `AG ${group.name}` : source.name;
}

function age(source: Source, now: number): string {
	const readAt = source.error?.last_good_at;
	return readAt ? `${duration(now / 1000 - readAt)} old` : "Old";
}

function problemView(title: string, state: "not_running" | "wrong_version" | "unreadable"): KeyView {
	const lines = {
		not_running: ["AiMeter", "isn't running"],
		wrong_version: ["Update this", "plugin"],
		unreadable: ["Can't read", "limits"],
	}[state];
	return { kind: "message", title, lines };
}

/** The same colours, in the same order of checks, as AiMeter's panel. A group's first limit is its shortest. */
export function limitColor(l: Limit, shortest: boolean): string {
	if (l.pace === "exhausted" || l.remaining_percent < 20) return COLORS.red;
	if (l.pace === "ahead" || l.remaining_percent < 50) return COLORS.amber;
	return shortest ? COLORS.blue : COLORS.green;
}

export function shortWindow({ window_minutes: m, label }: Limit): string {
	if (m === null) return label.length > 6 ? `${label.slice(0, 5)}…` : label;
	if (m === 10080) return "Wk";
	if (m % 1440 === 0) return `${m / 1440}d`;
	if (m % 60 === 0) return `${m / 60}h`;
	return `${m}m`;
}

/** Time until the reset. AiMeter applies resets itself, up to a minute late, so this stops at "<1m". */
export function timeLeft(l: Limit, now: number): string {
	if (l.resets_at !== null) return duration(l.resets_at - now / 1000);
	if (l.pace === "not_started") return "unused";
	return l.pace === "exhausted" ? "used up" : "–";
}

export function duration(seconds: number): string {
	const minutes = Math.floor(seconds / 60);
	if (minutes < 1) return "<1m";
	if (minutes < 60) return `${minutes}m`;
	const hours = Math.floor(minutes / 60);
	if (hours < 24) return minutes % 60 ? `${hours}h ${minutes % 60}m` : `${hours}h`;
	return hours % 24 ? `${Math.floor(hours / 24)}d ${hours % 24}h` : `${hours / 24}d`;
}

function resetClock(resetsAt: number, now: number): string {
	const at = new Date(resetsAt * 1000);
	const time = at.toLocaleTimeString([], { hour: "numeric", minute: "2-digit" });
	const days = (resetsAt * 1000 - now) / 86_400_000;
	if (at.toDateString() === new Date(now).toDateString()) return time;
	return days < 6
		? `${at.toLocaleDateString([], { weekday: "short" })} ${time}`
		: at.toLocaleDateString([], { month: "short", day: "numeric" });
}

/** A choice in a key's settings. */
export type Option = { label: string; group: string; window: number | null | "all" };

/** Everything a key for this source could show right now. */
export function limitOptions(snapshot: Snapshot, sourceId: string): Option[] {
	if (snapshot.state !== "ready") return [];
	const groups = snapshot.data.sources.find((s) => s.id === sourceId)?.groups ?? [];
	return groups.flatMap((g) => {
		const prefix = groups.length > 1 ? `${g.name}: ` : "";
		const single = g.limits.map((l): Option => ({ label: `${prefix}${l.label}`, group: g.name, window: l.window_minutes }));
		const all: Option = { label: `${prefix}All limits`, group: g.name, window: "all" };
		return single.length > 1 ? [all, ...single] : single;
	});
}

/** A user's choices for the infobar. Black with a 12-hour clock until they say otherwise. */
export type InfobarSettings = { background?: "black" | "white"; hour24?: boolean };

/** What Stream Deck Neo's infobar shows. A pressure is missing when AiMeter can't say what it is. */
export type InfobarView = {
	white: boolean;
	/** The date, or a limit, which has a colour. */
	left: { top: string; bottom: string; color?: string; dimmed?: boolean };
	thermal?: Level;
	memory?: Level;
	time: string;
	period: "AM" | "PM" | "";
};

/** The clock never depends on AiMeter. The date takes turns with the limits in use. */
export function infobarView(snapshot: Snapshot, settings: InfobarSettings, now: number, frame = 0): InfobarView {
	const at = new Date(now);
	const date = {
		top: at.toLocaleDateString([], { weekday: "long" }),
		bottom: at.toLocaleDateString([], { year: "2-digit", month: "numeric", day: "numeric" }),
	};
	const turns = [date, ...(snapshot.state === "ready" ? usedLimits(snapshot.data) : [])];
	const mac = snapshot.state === "ready" ? snapshot.data.mac : undefined;
	const hours = at.getHours();
	const minutes = String(at.getMinutes()).padStart(2, "0");
	return {
		white: settings.background === "white",
		left: turns[frame % turns.length]!,
		thermal: mac && THERMAL[mac.thermal_pressure],
		memory: mac && MEMORY[mac.memory_pressure],
		time: `${settings.hour24 ? String(hours).padStart(2, "0") : hours % 12 || 12}:${minutes}`,
		period: settings.hour24 ? "" : hours < 12 ? "AM" : "PM",
	};
}

const DAY = 1440;

/** At most one limit for each AI: its shortest, if that's under a day and partly used. */
function usedLimits({ sources }: LimitsFile): InfobarView["left"][] {
	return sources.flatMap((source) => {
		// Limits are listed shortest first. Antigravity's first group is Gemini, which stands for all of it here.
		const limit = source.groups[0]?.limits[0];
		if (!limit || limit.window_minutes === null || limit.window_minutes >= DAY || limit.remaining_percent >= 100) return [];
		return {
			top: `${source.id === "claude" ? "Claude" : source.name} ${shortWindow(limit)}`,
			bottom: `${Math.floor(limit.remaining_percent)}%`,
			color: limitColor(limit, true),
			dimmed: source.status === "error",
		};
	});
}
