// The settings page for one key. Stream Deck calls connectElgatoStreamDeckSocket when it opens.
const select = document.getElementById("limit");
const note = document.getElementById("note");

const NOTES = {
	ready: "Pressing the key opens the app.",
	not_running: "Open AiMeter to choose a limit. Pressing the key opens it too.",
	wrong_version: "This version of AiMeter needs a newer plugin.",
	unreadable: "AiMeter's limits file can't be read.",
};

window.connectElgatoStreamDeckSocket = (port, uuid, registerEvent, _info, actionInfo) => {
	const { action, payload } = JSON.parse(actionInfo);
	let settings = payload.settings;
	const socket = new WebSocket(`ws://127.0.0.1:${port}`);
	const send = (message) => socket.send(JSON.stringify(message));

	socket.onopen = () => {
		send({ event: registerEvent, uuid });
		send({ event: "sendToPlugin", action, context: uuid, payload: { event: "getOptions" } });
	};

	socket.onmessage = ({ data }) => {
		const message = JSON.parse(data);
		if (message.event === "didReceiveSettings") settings = message.payload.settings;
		if (message.event === "sendToPropertyInspector" && message.payload.event === "options") show(message.payload);
	};

	select.onchange = () => {
		settings = JSON.parse(select.value);
		send({ event: "setSettings", action, context: uuid, payload: settings });
	};

	function show({ state, options }) {
		const chosen = settings.group !== undefined;
		const isChosen = (o) => o.group === settings.group && o.window === settings.window;
		const items = options.map((o) => new Option(o.label, JSON.stringify({ group: o.group, window: o.window }), false, chosen && isChosen(o)));
		if (chosen && !options.some(isChosen)) {
			items.unshift(new Option("Your choice (not available now)", JSON.stringify(settings), true, true));
		} else if (items.length === 0) {
			items.push(new Option("No limits to choose from yet", "{}"));
		}
		select.replaceChildren(...items);
		select.disabled = options.length === 0;
		note.textContent = NOTES[state] ?? "";
	}
};
