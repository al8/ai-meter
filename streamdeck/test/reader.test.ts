import assert from "node:assert/strict";
import { mkdtempSync, rmSync, utimesSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { after, test } from "node:test";

import { LimitsReader } from "../src/limits.ts";
import { example } from "./example.ts";

const dir = mkdtempSync(join(tmpdir(), "ai-meter-"));
const file = join(dir, "limits.json");
after(() => rmSync(dir, { recursive: true }));

/** Writes the file with a modified time `age` seconds ago. */
function write(text: string, age = 0) {
	writeFileSync(file, text);
	const t = Date.now() / 1000 - age;
	utimesSync(file, t, t);
}

test("no file, and a file over 2 minutes old, both mean AiMeter isn't running", async () => {
	const reader = new LimitsReader(file);
	assert.equal((await reader.read()).state, "not_running");
	write(example, 110);
	assert.equal((await reader.read()).state, "ready");
	write(example, 130);
	assert.equal((await reader.read()).state, "not_running");
});

test("a fresh read picks up AiMeter coming back", async () => {
	const reader = new LimitsReader(file);
	write(example, 300);
	assert.equal((await reader.read()).state, "not_running");
	write(example.replace("57.5", "12.5"));
	const s = await reader.read();
	assert.equal(s.state === "ready" && s.data.sources[0]?.groups[0]?.limits[0]?.remaining_percent, 12.5);
});

test("a bad read keeps the last good one twice, then says so", async () => {
	const reader = new LimitsReader(file);
	write(example, 20);
	await reader.read();
	write("{", 10);
	assert.equal((await reader.read()).state, "ready");
	assert.equal((await reader.read()).state, "ready");
	assert.equal((await reader.read()).state, "unreadable");
	write(example);
	assert.equal((await reader.read()).state, "ready");
});
