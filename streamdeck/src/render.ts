import { COLORS, type InfobarView, type KeyView, type Level, type Row } from "./view.ts";

/*
 * Keys are drawn at 144 x 144 and shown at 72 x 72 on most Stream Decks, so
 * nothing here is smaller than 20. Stream Deck's SVG support is basic: keep to
 * plain shapes and text attributes, with no CSS, filters or text measuring.
 */
const FONT = `font-family="Arial"`;
const LEFT = 10;
const RIGHT = 134;
const WIDTH = RIGHT - LEFT;
const TRACK = "#2C2C32";
const MUTED = "#A1A1A8";

export function render(view: KeyView): string {
	const body = view.kind === "message" ? message(view) : view.kind === "menuBar" ? menuBar(view) : limits(view);
	return `<svg xmlns="http://www.w3.org/2000/svg" width="144" height="144" viewBox="0 0 144 144"><rect width="144" height="144" fill="#000000"/>${title(view.title)}${body}</svg>`;
}

/** The key colours are too pale for text on white. */
const ON_WHITE: Record<string, string> = {
	[COLORS.blue]: "#2563EB",
	[COLORS.green]: "#15803D",
	[COLORS.amber]: "#B45309",
	[COLORS.red]: "#DC2626",
};

/**
 * Stream Deck lights each of the Neo's touch buttons with the main colour of
 * about the outer 58 pixels on its side. A pressure icon and a line this wide at
 * each edge make the left one follow thermal pressure, and the right one memory
 * pressure. It takes both: with the icons in the middle, a blue limit beat the
 * line. Found by trying it on a Neo, not documented.
 */
const EDGE = 1;

/** Stream Deck Neo's infobar is 232 x 50: thermal pressure, the date or a limit, the time, then memory pressure. */
export function renderInfobar(v: InfobarView): string {
	const ink = v.white ? "#1C1C1E" : "#FFFFFF";
	const muted = v.white ? "#6B6B70" : MUTED;
	const track = v.white ? "#D1D1D6" : "#48484E";

	const { top, bottom, color, dimmed } = v.left;
	const small = (s: string, y: number) => text(s, 23, y, fit(s, 14, 70), muted, "start", true);
	const left = color
		? small(top, 18) + text(bottom, 23, 42, 23, v.white ? (ON_WHITE[color] ?? color) : color, "start", true, dimmed ? 0.55 : 1)
		: small(top, 21) + small(bottom, 39);

	const edge = (x: number, l: Level) => `<rect x="${x}" y="0" width="${EDGE}" height="50" fill="${l.color}"/>`;
	const thermal = v.thermal ? edge(0, v.thermal) + thermometerGauge(12, v.thermal, track) : "";
	const memory = v.memory ? edge(232 - EDGE, v.memory) + chipGauge(215, v.memory, track) : "";

	const time =
		text(v.time, v.period ? 177 : 199, 36, 30, ink, "end", true) +
		(v.period ? text(v.period, 200, 36, 12, muted, "end", true) : "");
	return `<svg xmlns="http://www.w3.org/2000/svg" width="232" height="50" viewBox="0 0 232 50"><rect width="232" height="50" fill="${v.white ? "#FFFFFF" : "#000000"}"/>${thermal}${left}${time}${memory}</svg>`;
}

/** With no room for the level's word, the icons fill up too, so that colour isn't the only sign. */
const fullness = (l: Level) => (l.color === COLORS.green ? 0.3 : l.color === COLORS.amber ? 0.65 : 1);

/** Over half full even when green: it has to outweigh a blue limit's digits to colour the touch button. "88%" has the most. */
function thermometerGauge(x: number, l: Level, track: string): string {
	const line = (top: number, width: number, stroke: string) =>
		`<path d="M${x} ${n(top)}V36" stroke="${stroke}" stroke-width="${width}" stroke-linecap="round"/>`;
	return line(10, 8, track) + `<circle cx="${x}" cy="37" r="7" fill="${l.color}"/>` + line(24 - 14 * fullness(l), 8, l.color);
}

function chipGauge(x: number, l: Level, track: string): string {
	const h = 18 * fullness(l);
	return (
		`<rect x="${x - 11}" y="14" width="22" height="18" fill="${track}"/><rect x="${x - 11}" y="${n(32 - h)}" width="22" height="${n(h)}" fill="${l.color}"/>` +
		[-9, -2, 5].map((dx) => `<rect x="${x + dx}" y="33" width="4" height="4" fill="${l.color}"/>`).join("")
	);
}

export const toDataUrl = (svg: string) => `data:image/svg+xml,${encodeURIComponent(svg)}`;

function title(s: string): string {
	return text(s, 72, 26, fit(s, 21, WIDTH), MUTED, "middle", true);
}

function message(v: Extract<KeyView, { kind: "message" }>): string {
	const big = v.big ? text(v.big, 72, 92, 52, "#FFFFFF", "middle", true) : "";
	const top = v.big ? 124 : 90 - (v.lines.length - 1) * 13;
	const size = Math.min(...v.lines.map((l) => fit(l, 22, WIDTH)));
	return big + v.lines.map((l, i) => text(l, 72, top + i * 26, size, "#E5E5EA", "middle")).join("");
}

function limits(v: Extract<KeyView, { kind: "limits" }>): string {
	const opacity = v.dimmed ? 0.45 : 1;
	const [only] = v.rows;
	let body: string;
	if (v.rows.length === 1 && only) {
		body = text(only.value, 72, 82, 50, valueColor(only), "middle", true, opacity) + bar(only, 94, 10, opacity);
	} else {
		// Rows share what's between the title and the bottom, or the footer when there is one.
		const height = ((v.footer ? 114 : 138) - 34) / v.rows.length;
		const size = Math.min(34, height - 12);
		body = v.rows
			.map((r, i) => {
				const base = 34 + height * i + size * 0.86;
				const valueSize = fit(r.value, size, 80);
				return (
					text(r.label, LEFT, base, Math.min(23, size), MUTED, "start", true, opacity) +
					text(r.value, RIGHT, base, valueSize, valueColor(r), "end", true, opacity) +
					bar(r, base + (v.footer ? 5 : 7), v.footer ? 7 : 8, opacity)
				);
			})
			.join("");
	}
	const footer = v.footer ? text(v.footer, 72, 132, fit(v.footer, 21, WIDTH), v.dimmed ? "#FF9F0A" : "#E5E5EA", "middle") : "";
	return body + footer;
}

/** With no bar, the number carries the limit's colour. */
function menuBar(v: Extract<KeyView, { kind: "menuBar" }>): string {
	return (
		text(v.value, 72, 78, fit(v.value, 50, WIDTH), v.color, "middle", true, v.dimmed ? 0.65 : 1) +
		thermometer(12, 90) +
		level(v.thermal, 107) +
		memoryChip(10, 119) +
		level(v.memory, 134)
	);
}

/** Even the widest word, "Moderate", fits at this size. */
const level = (l: Level, y: number) => text(l.word, 38, y, 21, l.color, "start", true);

const thermometer = (x: number, y: number) =>
	`<path d="M${x + 8} ${y + 2}V${y + 12}" stroke="${MUTED}" stroke-width="6" stroke-linecap="round"/><circle cx="${x + 8}" cy="${y + 14}" r="6" fill="${MUTED}"/>`;

const memoryChip = (x: number, y: number) =>
	`<rect x="${x}" y="${y}" width="20" height="11" rx="2" fill="${MUTED}"/>` +
	[3, 8, 13].map((dx) => `<rect x="${x + dx}" y="${y + 12}" width="4" height="4" fill="${MUTED}"/>`).join("");

/** With nothing left there's no bar to carry the colour, so the number does. */
const valueColor = (r: Row) => (r.percent < 1 ? r.color : "#FFFFFF");

function bar(r: Row, y: number, h: number, opacity: number): string {
	const w = (WIDTH * Math.max(0, Math.min(100, r.percent))) / 100;
	const track = `<rect x="${LEFT}" y="${n(y)}" width="${WIDTH}" height="${h}" rx="${h / 2}" fill="${TRACK}"/>`;
	// Narrower than its own rounded ends, a fill would look like more than is left.
	return w < 1 ? track : track + `<rect x="${LEFT}" y="${n(y)}" width="${n(w)}" height="${h}" rx="${n(Math.min(h, w) / 2)}" fill="${r.color}" fill-opacity="${opacity}"/>`;
}

function text(s: string, x: number, y: number, size: number, fill: string, anchor: string, bold = false, opacity = 1): string {
	return `<text x="${x}" y="${n(y)}" ${FONT} font-size="${n(size)}"${bold ? ` font-weight="bold"` : ""} fill="${fill}" fill-opacity="${opacity}" text-anchor="${anchor}">${escape(s)}</text>`;
}

/** Shrinks text that would be too wide, from a rough width per character. */
function fit(s: string, size: number, width: number): number {
	const ems = [...s].reduce((sum, c) => sum + (/[ .,:·'iIlj]/.test(c) ? 0.3 : /[mwMW%]/.test(c) ? 0.89 : 0.6), 0);
	return Math.min(size, width / ems);
}

const n = (x: number) => Math.round(x * 10) / 10;

const escape = (s: string) => s.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]!);
