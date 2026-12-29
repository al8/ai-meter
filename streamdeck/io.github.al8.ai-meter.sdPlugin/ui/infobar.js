// The infobar's settings page. Stream Deck calls connectElgatoStreamDeckSocket when it opens.
const background = document.getElementById("background");
const clock = document.getElementById("clock");

window.connectElgatoStreamDeckSocket = (port, uuid, registerEvent, _info, actionInfo) => {
	const { action, payload } = JSON.parse(actionInfo);
	const socket = new WebSocket(`ws://127.0.0.1:${port}`);
	const send = (message) => socket.send(JSON.stringify(message));
	const show = (settings) => {
		background.value = settings.background ?? "black";
		clock.value = settings.hour24 ? "24" : "12";
	};

	show(payload.settings);
	socket.onopen = () => send({ event: registerEvent, uuid });
	socket.onmessage = ({ data }) => {
		const message = JSON.parse(data);
		if (message.event === "didReceiveSettings") show(message.payload.settings);
	};
	background.onchange = clock.onchange = () =>
		send({ event: "setSettings", action, context: uuid, payload: { background: background.value, hour24: clock.value === "24" } });
};
