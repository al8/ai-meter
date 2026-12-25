import streamDeck from "@elgato/streamdeck";

import { AntigravityKey, ClaudeCodeKey, CodexKey, keys, MenuBarKey } from "./actions.ts";

streamDeck.logger.setLevel("info");

streamDeck.actions.registerAction(new ClaudeCodeKey());
streamDeck.actions.registerAction(new CodexKey());
streamDeck.actions.registerAction(new AntigravityKey());
streamDeck.actions.registerAction(new MenuBarKey());
streamDeck.system.onSystemDidWakeUp(() => void keys.refresh());

streamDeck.connect();
