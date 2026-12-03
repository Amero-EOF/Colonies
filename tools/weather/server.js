// Local bridge for the Colonies Weather Studio plugin.
// Edits an entry's Weight (rarity) and Time (Day/Night/Both) in WeatherData's WEATHER table.
// Rojo then syncs the edited file back into Studio, and the plugin reloads on the Source change.
// Run from the Colonies dir:  node tools/weather/server.js
"use strict";

const http = require("http");
const fs = require("fs");
const path = require("path");

const PORT = 34902;
const ROOT = path.resolve(__dirname, "..", "..");
const FILE = path.join(ROOT, "src", "shared", "Weather", "WeatherData.luau");
const TABLE_START = "const WEATHER:";
const TIMES = ["Day", "Night", "Both"];
const IDENT = /^[A-Za-z][A-Za-z0-9_]*$/;
const MAX_WEIGHT = 10000;

function readFile() {
	const text = fs.readFileSync(FILE, "utf8");
	const eol = text.includes("\r\n") ? "\r\n" : "\n";
	return { lines: text.split(/\r?\n/), eol };
}

// [first, last] line of one entry: "\tId = { ... }," on one line, or "\tId = {" ... "\t},"
function entryRange(lines, id) {
	const start = lines.findIndex((l) => l.startsWith(TABLE_START));
	if (start < 0) throw new Error("WEATHER table not found in WeatherData.luau");
	const end = lines.findIndex((l, i) => i > start && /^}/.test(l));
	if (end < 0) throw new Error("WEATHER table has no closing brace");
	const first = lines.findIndex((l, i) => i > start && i < end && l.startsWith(`\t${id} = {`));
	if (first < 0) throw new Error(`${id} not found in WEATHER`);
	if (lines[first].trimEnd().endsWith("},")) return [first, first];
	const last = lines.findIndex((l, i) => i > first && i < end && l === "\t},");
	if (last < 0) throw new Error(`${id}: unexpected layout; edit by hand`);
	return [first, last];
}

function replaceField(lines, first, last, pattern, value, label) {
	for (let i = first; i <= last; i++) {
		if (pattern.test(lines[i])) {
			lines[i] = lines[i].replace(pattern, value);
			return;
		}
	}
	throw new Error(`${label} field not found; edit by hand`);
}

function update(msg) {
	if (!msg || typeof msg.id !== "string" || !IDENT.test(msg.id)) throw new Error("bad id");
	const { lines, eol } = readFile();
	const [first, last] = entryRange(lines, msg.id);
	if (msg.weight !== undefined) {
		const w = msg.weight;
		if (typeof w !== "number" || !Number.isFinite(w) || w < 0 || w > MAX_WEIGHT) {
			throw new Error(`Weight must be a number 0..${MAX_WEIGHT}`);
		}
		const text = String(Math.round(w * 100) / 100);
		replaceField(lines, first, last, /Weight = [0-9.]+/, `Weight = ${text}`, "Weight");
	}
	if (msg.time !== undefined) {
		if (!TIMES.includes(msg.time)) throw new Error(`Time must be ${TIMES.join(", ")}`);
		replaceField(lines, first, last, /Time = "[A-Za-z]+"/, `Time = "${msg.time}"`, "Time");
	}
	fs.writeFileSync(FILE, lines.join(eol));
	return { id: msg.id };
}

function send(res, status, body) {
	res.writeHead(status, { "Content-Type": "application/json" });
	res.end(JSON.stringify(body));
}

http.createServer((req, res) => {
	if (req.url !== "/weather") return send(res, 404, { error: "not found" });
	if (req.method === "GET") return send(res, 200, { ok: true });
	if (req.method !== "POST") return send(res, 405, { error: "method" });
	let body = "";
	req.on("data", (chunk) => (body += chunk));
	req.on("end", () => {
		try {
			const msg = JSON.parse(body);
			const result = update(msg);
			console.log(`update ${result.id} weight=${msg.weight ?? "-"} time=${msg.time ?? "-"}`);
			send(res, 200, result);
		} catch (err) {
			send(res, 400, { error: String(err.message || err) });
		}
	});
}).listen(PORT, "127.0.0.1", () => {
	console.log(`Colonies weather bridge on http://127.0.0.1:${PORT}/weather`);
});
