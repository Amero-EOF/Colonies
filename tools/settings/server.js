// Local bridge for the Colonies Settings Studio plugin.
// Scans src/ for top-level literal constants (`const NAME = 12 -- note`) and rewrites them on
// request. Rojo then syncs the edited file back into Studio.
// Run from the Colonies dir:  node tools/settings/server.js
"use strict";

const http = require("http");
const fs = require("fs");
const path = require("path");

const PORT = 34900;
const ROOT = path.resolve(__dirname, "..", "..");
const SRC = path.join(ROOT, "src");

// const NAME[: type] = <number|true|false|"string"> [-- comment]
const CONST_RE = /^const ([A-Z][A-Z0-9_]*)(\s*:\s*\w+\??)?(\s*=\s*)(-?\d+(?:\.\d+)?|true|false|"[^"\\]*")(\s*(?:--(.*))?)$/;

function walk(dir, out) {
	for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
		const full = path.join(dir, entry.name);
		if (entry.isDirectory()) walk(full, out);
		else if (/\.luau?$/.test(entry.name)) out.push(full);
	}
	return out;
}

function typeOf(raw) {
	if (raw === "true" || raw === "false") return "boolean";
	if (raw.startsWith('"')) return "string";
	return "number";
}

function scanFile(full) {
	const lines = fs.readFileSync(full, "utf8").split(/\r?\n/);
	const rel = path.relative(ROOT, full).split(path.sep).join("/");
	const found = [];
	lines.forEach((line, i) => {
		const m = CONST_RE.exec(line);
		if (!m) return;
		// Comment lines directly above, plus the trailing comment
		const notes = [];
		for (let j = i - 1; j >= 0; j--) {
			const above = lines[j].trim();
			if (!above.startsWith("--") || above.startsWith("--!")) break;
			notes.unshift(above.replace(/^--\s?/, ""));
		}
		if (m[6]) notes.push(m[6].trim());
		const raw = m[4];
		found.push({
			file: rel,
			line: i + 1,
			name: m[1],
			type: typeOf(raw),
			value: typeOf(raw) === "string" ? raw.slice(1, -1) : raw,
			note: notes.join(" "),
		});
	});
	return found;
}

function scanAll() {
	return walk(SRC, []).flatMap(scanFile);
}

function validValue(type, value) {
	if (typeof value !== "string") return false;
	if (type === "number") return /^-?\d+(\.\d+)?$/.test(value);
	if (type === "boolean") return value === "true" || value === "false";
	return !/["\\\r\n]/.test(value);
}

function setValue({ file, line, name, value }) {
	if (typeof file !== "string" || !Number.isInteger(line)) throw new Error("bad request");
	const full = path.resolve(ROOT, file);
	if (!full.startsWith(SRC + path.sep) || !fs.existsSync(full)) throw new Error("file outside src");

	const text = fs.readFileSync(full, "utf8");
	const eol = text.includes("\r\n") ? "\r\n" : "\n";
	const lines = text.split(/\r?\n/);
	const m = CONST_RE.exec(lines[line - 1] || "");
	if (!m || m[1] !== name) throw new Error(`${name} moved; refresh`);

	const type = typeOf(m[4]);
	if (!validValue(type, value)) throw new Error(`invalid ${type}: ${value}`);
	const raw = type === "string" ? `"${value}"` : value;
	lines[line - 1] = `const ${m[1]}${m[2] || ""}${m[3]}${raw}${m[5]}`;
	fs.writeFileSync(full, lines.join(eol));
	return { file, line, name, type, value };
}

function send(res, status, body) {
	res.writeHead(status, { "Content-Type": "application/json" });
	res.end(JSON.stringify(body));
}

http.createServer((req, res) => {
	if (req.url !== "/settings") return send(res, 404, { error: "not found" });
	if (req.method === "GET") {
		try {
			return send(res, 200, scanAll());
		} catch (err) {
			return send(res, 500, { error: String(err.message || err) });
		}
	}
	if (req.method !== "POST") return send(res, 405, { error: "method" });
	let body = "";
	req.on("data", (chunk) => (body += chunk));
	req.on("end", () => {
		try {
			const result = setValue(JSON.parse(body));
			console.log(`set ${result.file}:${result.line} ${result.name} = ${result.value}`);
			send(res, 200, result);
		} catch (err) {
			send(res, 400, { error: String(err.message || err) });
		}
	});
}).listen(PORT, "127.0.0.1", () => {
	console.log(`Colonies settings bridge on http://127.0.0.1:${PORT}/settings (${scanAll().length} settings)`);
});
