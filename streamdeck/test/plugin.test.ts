import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import type { AddressInfo } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
// @ts-ignore: no types needed for a test
import { WebSocketServer } from "ws";

import { example } from "./example.ts";

const bundle = fileURLToPath(new URL("../io.github.al8.ai-meter.sdPlugin/bin/plugin.js", import.meta.url));

/** Runs the built plugin against a stand-in for the Stream Deck app. */
test("the built plugin draws keys, follows the file, and answers its settings page", { skip: !existsSync(bundle) && "run npm run build first", timeout: 40_000 }, async (t) => {
	const dir = mkdtempSync(join(tmpdir(), "ai-meter-"));
	const file = join(dir, "limits.json");
	writeFileSync(file, example);
	// Stands in for macOS's `open`, so that the test opens nothing.
	const opened = join(dir, "opened");
	const open = join(dir, "open");
	writeFileSync(open, `#!/bin/sh\necho "$2" >> "${opened}"\nexit 1\n`, { mode: 0o755 });

	const server = new WebSocketServer({ port: 0, host: "127.0.0.1" });
	const received: any[] = [];
	const waiting: { match: (m: any) => boolean; done: (m: any) => void }[] = [];
	let socket: any;
	const next = (match: (m: any) => boolean): Promise<any> => {
		const i = received.findIndex(match);
		if (i >= 0) return Promise.resolve(received.splice(i, 1)[0]);
		return new Promise((done) => waiting.push({ match, done }));
	};
	server.on("connection", (s: any) => {
		socket = s;
		s.on("message", (raw: Buffer) => {
			const m = JSON.parse(raw.toString());
			const i = waiting.findIndex((w) => w.match(m));
			if (i >= 0) waiting.splice(i, 1)[0]!.done(m);
			else received.push(m);
		});
	});
	await new Promise((r) => server.once("listening", r));

	const uuid = "io.github.al8.ai-meter";
	const info = {
		application: { font: "Arial", language: "en", platform: "mac", platformVersion: "15", version: "8.0.0" },
		plugin: { uuid, version: "0.1.0.0" },
		devicePixelRatio: 2,
		colors: {},
		devices: [{ id: "deck", name: "Deck", size: { columns: 5, rows: 3 }, type: 0 }],
	};
	const plugin = spawn(
		process.execPath,
		[bundle, "-port", String((server.address() as AddressInfo).port), "-pluginUUID", uuid, "-registerEvent", "registerPlugin", "-info", JSON.stringify(info)],
		{ cwd: join(bundle, "../.."), env: { ...process.env, AIMETER_LIMITS_FILE: file, AIMETER_OPEN: open }, signal: t.signal, stdio: ["ignore", "inherit", "inherit"] },
	);
	const image = async (context: string) => decodeURIComponent((await next((m) => m.event === "setImage" && m.context === context)).payload.image);
	const send = (event: string, kind: string, context: string, payload: object) =>
		socket.send(JSON.stringify({ event, action: `${uuid}.${kind}`, context, device: "deck", payload }));
	const key = (settings: object, column = 0) => ({ controller: "Keypad", coordinates: { column, row: 0 }, isInMultiAction: false, resources: {}, settings });

	plugin.on("error", () => {}); // The signal stops it if the test times out.

	try {
		await next((m) => m.event === "registerPlugin" && m.uuid === uuid);

		send("willAppear", "claude", "A", key({}));
		assert.match(await image("A"), /Claude Code.*>0%<.*>64%</s);

		send("willAppear", "menu-bar", "B", key({}, 1));
		assert.match(await image("B"), />0%</);

		send("didReceiveSettings", "claude", "A", key({ group: "Plan", window: 10080 }));
		assert.match(await image("A"), />64%</);
		// The bottom line swaps by itself, with the percentage still there.
		assert.match(await image("A"), />64%</);

		send("propertyInspectorDidAppear", "claude", "A", {});
		send("sendToPlugin", "claude", "A", { event: "getOptions" });
		const reply = await next((m) => m.event === "sendToPropertyInspector");
		assert.deepEqual(reply.payload.options.map((o: any) => o.label), ["All limits", "5-hour", "Weekly"]);

		send("willAppear", "codex", "C", key({}, 2));
		send("willAppear", "antigravity", "D", key({}, 3));
		await Promise.all([image("C"), image("D")]);

		const bar = async () => decodeURIComponent((await next((m) => m.event === "setFeedback" && m.context === "E")).payload.bar);
		const infobar = (settings: object) => ({ controller: "Neo", coordinates: { column: 1, row: 0 }, isInMultiAction: false, resources: {}, settings });
		send("willAppear", "infobar", "E", infobar({}));
		assert.equal((await next((m) => m.event === "setFeedbackLayout" && m.context === "E")).payload.layout, "layouts/infobar.json");
		assert.match(await bar(), /fill="#000000".*>[AP]M</s);
		send("didReceiveSettings", "infobar", "E", infobar({ background: "white", hour24: true }));
		for (let svg = ""; !svg.includes('height="50" fill="#FFFFFF"'); ) svg = await bar();
		// It takes its turns by itself.
		for (let svg = ""; !svg.includes(">Antigravity 5h<"); ) svg = await bar();

		// A press opens the source's app. This stand-in fails, so the key shows an alert, which says it has run.
		for (const [kind, context] of [["claude", "A"], ["codex", "C"], ["antigravity", "D"], ["menu-bar", "B"]] as const) {
			send("keyDown", kind, context, key({}));
			await next((m) => m.event === "showAlert" && m.context === context);
		}
		const claude = "com.anthropic.claudefordesktop";
		assert.deepEqual(readFileSync(opened, "utf8").trim().split("\n"), [claude, "com.openai.codex", "com.google.antigravity", claude]);

		// AiMeter writes new numbers; the next check, within a second, shows them.
		writeFileSync(file, example.replace('"remaining_percent": 64', '"remaining_percent": 41'));
		for (let svg = ""; !svg.includes(">41%<"); ) svg = await image("A");

		// With AiMeter gone, a press opens that instead.
		rmSync(file);
		for (let svg = ""; !svg.includes("running"); ) svg = await image("A");
		send("keyDown", "claude", "A", key({}));
		await next((m) => m.event === "showAlert" && m.context === "A");
		assert.match(readFileSync(opened, "utf8"), /local\.aimeter\.AiMeter\n$/);
	} finally {
		plugin.kill();
		server.close();
		socket?.terminate();
		rmSync(dir, { recursive: true });
	}
});
