import streamDeck, {
	action,
	type DidReceiveSettingsEvent,
	type KeyDownEvent,
	type SendToPluginEvent,
	SingletonAction,
	type WillAppearEvent,
	type WillDisappearEvent,
} from "@elgato/streamdeck";
import { execFile } from "node:child_process";

import { LimitsReader, type Snapshot } from "./limits.ts";
import { render, renderInfobar, toDataUrl } from "./render.ts";
import { infobarView, type InfobarSettings, type KeyView, limitOptions, type LimitSettings, menuBarView, sourceView } from "./view.ts";

/** How often to check the file and redraw what changed. Every second, so that the infobar's clock is on time. */
const TICK_MS = 1_000;

/** How many ticks before a key swaps its bottom line, and before the infobar takes its next turn. */
const KEY_TICKS = 4;
const INFOBAR_TICKS = 2;

/** What a press opens, by source `id`. */
const APPS: Record<string, string> = {
	antigravity: "com.google.antigravity",
	claude: "com.anthropic.claudefordesktop",
	codex: "com.openai.codex", // The ChatGPT app, which has Codex in it.
};
const AIMETER = "local.aimeter.AiMeter";

/** Draws a key or the infobar with its settings. `tick` counts up every second. */
type Draw = (snapshot: Snapshot, now: number, tick: number) => string;
type Key = { draw: Draw; send: (image: string) => Promise<void>; drawn?: string };
type ViewOf = (snapshot: Snapshot, settings: LimitSettings, now: number, frame: number) => KeyView;

/** Every key on show, and the infobar. They share one reader and one timer, which runs only while there are any. */
class Keys {
	readonly #keys = new Map<string, Key>();
	readonly #reader = new LimitsReader(process.env.AIMETER_LIMITS_FILE);
	#timer: NodeJS.Timeout | undefined;
	/** Shared, so that every key swaps its bottom line at the same moment. */
	#tick = 0;
	snapshot: Snapshot = { state: "not_running" };

	async add(id: string, draw: Draw, send: Key["send"]): Promise<void> {
		this.#keys.set(id, { draw, send });
		this.#timer ??= setInterval(() => {
			this.#tick++;
			void this.refresh();
		}, TICK_MS);
		await this.refresh();
	}

	remove(id: string): void {
		this.#keys.delete(id);
		if (this.#keys.size === 0) {
			clearInterval(this.#timer);
			this.#timer = undefined;
		}
	}

	async update(id: string, draw: Draw): Promise<void> {
		const key = this.#keys.get(id);
		if (!key) return;
		key.draw = draw;
		await this.#draw(key);
	}

	async refresh(): Promise<void> {
		this.snapshot = await this.#reader.read();
		await Promise.all([...this.#keys.values()].map((k) => this.#draw(k)));
	}

	async #draw(key: Key): Promise<void> {
		const svg = key.draw(this.snapshot, Date.now(), this.#tick);
		if (svg === key.drawn) return;
		key.drawn = svg;
		await key.send(toDataUrl(svg));
	}
}

export const keys = new Keys();

abstract class LimitKey extends SingletonAction<LimitSettings> {
	protected abstract readonly view: ViewOf;
	/** The source whose app a press opens. */
	protected abstract source(): string | null;

	#draw(settings: LimitSettings): Draw {
		return (snapshot, now, tick) => render(this.view(snapshot, settings, now, Math.floor(tick / KEY_TICKS)));
	}

	override async onWillAppear(ev: WillAppearEvent<LimitSettings>): Promise<void> {
		const { action } = ev;
		if (action.isKey()) await keys.add(action.id, this.#draw(ev.payload.settings), (image) => action.setImage(image));
	}

	override onWillDisappear(ev: WillDisappearEvent<LimitSettings>): void {
		keys.remove(ev.action.id);
	}

	override async onDidReceiveSettings(ev: DidReceiveSettingsEvent<LimitSettings>): Promise<void> {
		await keys.update(ev.action.id, this.#draw(ev.payload.settings));
	}

	override async onKeyDown(ev: KeyDownEvent<LimitSettings>): Promise<void> {
		const app = (keys.snapshot.state !== "not_running" && APPS[this.source() ?? ""]) || AIMETER;
		execFile(process.env.AIMETER_OPEN ?? "/usr/bin/open", ["-b", app], (error) => {
			if (!error) return;
			streamDeck.logger.warn(`Couldn't open ${app}`, error.message);
			void ev.action.showAlert();
		});
	}
}

abstract class SourceKey extends LimitKey {
	protected abstract readonly sourceId: string;
	protected abstract readonly sourceName: string;
	protected readonly view: ViewOf = (snapshot, settings, now, frame) =>
		sourceView(snapshot, this.sourceId, this.sourceName, settings, now, frame);
	protected source = () => this.sourceId;

	/** The settings page asks what it can offer, since that depends on the user's plans. */
	override async onSendToPlugin(ev: SendToPluginEvent<{ event?: string }, LimitSettings>): Promise<void> {
		if (ev.payload.event !== "getOptions") return;
		await keys.refresh();
		await streamDeck.ui.sendToPropertyInspector({
			event: "options",
			state: keys.snapshot.state,
			options: limitOptions(keys.snapshot, this.sourceId),
		});
	}
}

@action({ UUID: "io.github.al8.ai-meter.claude" })
export class ClaudeCodeKey extends SourceKey {
	protected readonly sourceId = "claude";
	protected readonly sourceName = "Claude Code";
}

@action({ UUID: "io.github.al8.ai-meter.codex" })
export class CodexKey extends SourceKey {
	protected readonly sourceId = "codex";
	protected readonly sourceName = "Codex";
}

@action({ UUID: "io.github.al8.ai-meter.antigravity" })
export class AntigravityKey extends SourceKey {
	protected readonly sourceId = "antigravity";
	protected readonly sourceName = "Antigravity";
}

@action({ UUID: "io.github.al8.ai-meter.menu-bar" })
export class MenuBarKey extends LimitKey {
	protected readonly view: ViewOf = (snapshot) => menuBarView(snapshot);
	protected source = () => (keys.snapshot.state === "ready" ? keys.snapshot.data.menu_bar.source : null);
}

/** Stream Deck Neo's infobar. */
@action({ UUID: "io.github.al8.ai-meter.infobar" })
export class Infobar extends SingletonAction<InfobarSettings> {
	#draw(settings: InfobarSettings): Draw {
		return (snapshot, now, tick) => renderInfobar(infobarView(snapshot, settings, now, Math.floor(tick / INFOBAR_TICKS)));
	}

	override async onWillAppear(ev: WillAppearEvent<InfobarSettings>): Promise<void> {
		const { action } = ev;
		if (!action.isNeoInfobar()) return;
		await action.setFeedbackLayout("layouts/infobar.json");
		await keys.add(action.id, this.#draw(ev.payload.settings), (bar) => action.setFeedback({ bar }));
	}

	override onWillDisappear(ev: WillDisappearEvent<InfobarSettings>): void {
		keys.remove(ev.action.id);
	}

	override async onDidReceiveSettings(ev: DidReceiveSettingsEvent<InfobarSettings>): Promise<void> {
		await keys.update(ev.action.id, this.#draw(ev.payload.settings));
	}
}
