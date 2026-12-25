import { readFileSync } from "node:fs";

/** The example in docs/limits-file.md, which AiMeter's own tests check against what it writes. */
export const example = /^```json\n(\{\n.*?)^```/ms.exec(
	readFileSync(new URL("../../docs/limits-file.md", import.meta.url), "utf8"),
)![1]!;

/** A time that suits the example's numbers. */
export const EXAMPLE_NOW = 1798168800_000;
