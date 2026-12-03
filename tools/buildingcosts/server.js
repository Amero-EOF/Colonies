// Local bridge for the Colonies Building Costs Studio plugin.
// Rewrites the override table in src/shared/Buildings/BuildingCostData.luau. Rojo then syncs the
// edited file back into Studio, and the plugin reloads when the module's Source changes.
// Run from the Colonies dir:  node tools/buildingcosts/server.js
"use strict";

const http = require("http");
const fs = require("fs");
const path = require("path");

const PORT = 34903;
const ROOT = path.resolve(__dirname, "..", "..");
const FILE = path.join(ROOT, "src", "shared", "Buildings", "BuildingCostData.luau");
const DATA_FILE = path.join(ROOT, "src", "shared", "Buildings", "BuildingData.luau");
const TABLE_START = "const BuildingCostData";
const TABLE_HEAD = "const BuildingCostData: { [string]: { [number]: { [string]: number } } } = {";
const RETURN_LINE = "return BuildingCostData";
const MAX_LEVEL = 20;
const MAX_COUNT = 9999;
const MAX_ITEMS = 12;
const IDENT = /^[A-Za-z][A-Za-z0-9_]*$/;
// stylua-friendly: level lines longer than this go one item per line
const MAX_LINE = 100;

function readFile() {
	const text = fs.readFileSync(FILE, "utf8");
	const eol = text.includes("\r\n") ? "\r\n" : "\n";
	return { lines: text.split(/\r?\n/), eol };
}

// [table start line, return line] in BuildingCostData.luau
function tableRange(lines) {
	const start = lines.findIndex((l) => l.startsWith(TABLE_START));
	const end = lines.findIndex((l, i) => i > start && l.startsWith(RETURN_LINE));
	if (start < 0 || end < 0) throw new Error("BuildingCostData.luau: table or return line not found");
	return [start, end];
}

function parsePairs(text, where) {
	const cost = {};
	for (const part of text.split(",")) {
		if (part.trim() === "") continue;
		const m = /^\s*([A-Za-z][A-Za-z0-9_]*)\s*=\s*(\d+)\s*$/.exec(part);
		if (!m) throw new Error(`${where}: can't read "${part.trim()}"; fix by hand`);
		cost[m[1]] = Number(m[2]);
	}
	return cost;
}

// { [BuildingId]: { [level]: { [item]: count } } } from the file (the layout this bridge writes)
function parse() {
	const { lines } = readFile();
	const [start, end] = tableRange(lines);
	const data = {};
	if (/=\s*\{\s*\}\s*$/.test(lines[start])) return data;
	let building = null;
	let level = null;
	for (let i = start + 1; i < end; i++) {
		const line = lines[i];
		const where = `BuildingCostData.luau:${i + 1}`;
		let m;
		if (line.trim() === "" || line.trim().startsWith("--") || line === "}") continue;
		if (level !== null) {
			if ((m = /^\t\t\t([A-Za-z][A-Za-z0-9_]*) = (\d+),$/.exec(line))) data[building][level][m[1]] = Number(m[2]);
			else if (line === "\t\t},") level = null;
			else throw new Error(`${where}: unexpected line; fix by hand`);
		} else if ((m = /^\t([A-Za-z][A-Za-z0-9_]*) = \{(\},)?$/.exec(line))) {
			building = m[1];
			data[building] = data[building] || {};
		} else if (building && (m = /^\t\t\[(\d+)\] = \{(.*)\},$/.exec(line))) {
			data[building][Number(m[1])] = parsePairs(m[2], where);
		} else if (building && (m = /^\t\t\[(\d+)\] = \{$/.exec(line))) {
			level = Number(m[1]);
			data[building][level] = {};
		} else if (line === "\t},") {
			building = null;
		} else {
			throw new Error(`${where}: unexpected line; fix by hand`);
		}
	}
	return data;
}

function write(data) {
	const out = [];
	const ids = Object.keys(data).filter((id) => Object.keys(data[id]).length > 0).sort();
	if (ids.length === 0) {
		out.push(TABLE_HEAD + "}");
	} else {
		out.push(TABLE_HEAD);
		for (const id of ids) {
			out.push(`\t${id} = {`);
			for (const level of Object.keys(data[id]).map(Number).sort((a, b) => a - b)) {
				const pairs = Object.entries(data[id][level]).map(([item, n]) => `${item} = ${n}`);
				const inline = pairs.length ? `\t\t[${level}] = { ${pairs.join(", ")} },` : `\t\t[${level}] = {},`;
				if (inline.replace(/\t/g, "    ").length <= MAX_LINE) out.push(inline);
				else out.push(`\t\t[${level}] = {`, ...pairs.map((p) => `\t\t\t${p},`), "\t\t},");
			}
			out.push("\t},");
		}
		out.push("}");
	}
	out.push("");
	const { lines, eol } = readFile();
	const [start, end] = tableRange(lines);
	lines.splice(start, end - start, ...out);
	fs.writeFileSync(FILE, lines.join(eol));
}

function buildingId(id) {
	if (typeof id !== "string" || !IDENT.test(id)) throw new Error("bad building id");
	if (!fs.readFileSync(DATA_FILE, "utf8").includes(`Id = "${id}",`)) throw new Error(`${id} is not in BuildingData`);
	return id;
}

function levelOf(level) {
	if (!Number.isInteger(level) || level < 1 || level > MAX_LEVEL) throw new Error(`level must be 1..${MAX_LEVEL}`);
	return level;
}

function costOf(list) {
	if (!Array.isArray(list) || list.length > MAX_ITEMS) throw new Error(`cost: 0..${MAX_ITEMS} items`);
	const cost = {};
	for (const e of list) {
		if (!e || typeof e.Item !== "string" || !IDENT.test(e.Item)) throw new Error("cost: bad item");
		if (!Number.isInteger(e.Count) || e.Count < 1 || e.Count > MAX_COUNT) {
			throw new Error(`${e.Item}: count must be 1..${MAX_COUNT}`);
		}
		if (e.Item in cost) throw new Error(`${e.Item} listed twice`);
		cost[e.Item] = e.Count;
	}
	return cost;
}

function handle(msg) {
	const id = buildingId(msg.id);
	const data = parse();
	if (msg.action === "set") {
		const level = levelOf(msg.level);
		data[id] = data[id] || {};
		data[id][level] = costOf(msg.cost);
	} else if (msg.action === "clear") {
		const level = levelOf(msg.level);
		if (data[id]) delete data[id][level];
	} else if (msg.action === "clearAll") {
		delete data[id];
	} else {
		throw new Error("unknown action");
	}
	write(data);
	return { id, level: msg.level ?? null };
}

function send(res, status, body) {
	res.writeHead(status, { "Content-Type": "application/json" });
	res.end(JSON.stringify(body));
}

http.createServer((req, res) => {
	if (req.url !== "/costs") return send(res, 404, { error: "not found" });
	if (req.method === "GET") {
		try {
			return send(res, 200, { overrides: parse() });
		} catch (err) {
			return send(res, 500, { error: String(err.message || err) });
		}
	}
	if (req.method !== "POST") return send(res, 405, { error: "method" });
	let body = "";
	req.on("data", (chunk) => (body += chunk));
	req.on("end", () => {
		try {
			const msg = JSON.parse(body);
			const result = handle(msg);
			console.log(`${msg.action} ${result.id}${result.level ? ` L${result.level}` : ""}`);
			send(res, 200, result);
		} catch (err) {
			send(res, 400, { error: String(err.message || err) });
		}
	});
}).listen(PORT, "127.0.0.1", () => {
	console.log(`Colonies building costs bridge on http://127.0.0.1:${PORT}/costs (${Object.keys(parse()).length} buildings overridden)`);
});
