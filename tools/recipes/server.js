// Local bridge for the Colonies Recipes Studio plugin.
// Adds and removes entries in RecipeData's PROFESSION_RECIPES list. Rojo then syncs the edited
// file back into Studio, and the plugin reloads when the module's Source changes.
// Run from the Colonies dir:  node tools/recipes/server.js
"use strict";

const http = require("http");
const fs = require("fs");
const path = require("path");

const PORT = 34901;
const ROOT = path.resolve(__dirname, "..", "..");
const FILE = path.join(ROOT, "src", "shared", "Crafting", "RecipeData.luau");
const LIST_START = "const PROFESSION_RECIPES";
const MAX_TIER = 3;
const MAX_LEVEL = 100;
const PROFESSIONS = ["Fishing", "Herbalism", "Smithing", "Enchanting", "Lockpicking"];
const IDENT = /^[A-Za-z][A-Za-z0-9_]*$/;
// stylua-friendly: ingredient lists longer than this go one per line
const MAX_LINE = 100;

function readFile() {
	const text = fs.readFileSync(FILE, "utf8");
	const eol = text.includes("\r\n") ? "\r\n" : "\n";
	return { lines: text.split(/\r?\n/), eol };
}

// [first entry line, closing "}" line] of the PROFESSION_RECIPES table
function listRange(lines) {
	const start = lines.findIndex((l) => l.startsWith(LIST_START));
	if (start < 0) throw new Error("PROFESSION_RECIPES not found in RecipeData.luau");
	const end = lines.findIndex((l, i) => i > start && l === "}");
	if (end < 0) throw new Error("PROFESSION_RECIPES has no closing brace");
	return [start + 1, end];
}

// Ids defined in the editable list (the rest are generated from EquipmentData)
function listedIds() {
	const { lines } = readFile();
	const [from, to] = listRange(lines);
	const ids = [];
	for (let i = from; i < to; i++) {
		const m = /^\t\tId = "([^"]+)",$/.exec(lines[i]);
		if (m) ids.push(m[1]);
	}
	return ids;
}

function quote(text) {
	// Same choice stylua makes, so the file stays formatted
	if (text.includes('"') && !text.includes("'")) return `'${text.replace(/\\/g, "\\\\")}'`;
	return `"${text.replace(/\\/g, "\\\\").replace(/"/g, '\\"')}"`;
}

function int(value, min, max, label) {
	if (!Number.isInteger(value) || value < min || value > max) {
		throw new Error(`${label} must be a whole number ${min}..${max}`);
	}
	return value;
}

function ingredient(entry, label) {
	if (!entry || typeof entry.Item !== "string" || !IDENT.test(entry.Item)) {
		throw new Error(`${label}: bad item`);
	}
	return `{ Item = ${quote(entry.Item)}, Count = ${int(entry.Count, 1, 999, `${label} count`)} }`;
}

function validText(value, label, optional) {
	if (value === undefined || value === null || value === "") {
		if (optional) return null;
		throw new Error(`${label} is required`);
	}
	if (typeof value !== "string" || /[\r\n]/.test(value)) throw new Error(`${label}: one line of text`);
	return value.trim();
}

function recipeLines(r) {
	if (typeof r.Id !== "string" || !IDENT.test(r.Id)) throw new Error("Id: letters, digits and _ only");
	const name = validText(r.Name, "Name");
	const tier = int(r.Tier, 1, MAX_TIER, "Tier");
	if (!Array.isArray(r.Inputs) || r.Inputs.length === 0 || r.Inputs.length > 8) {
		throw new Error("Inputs: 1..8 ingredients");
	}
	const inputs = r.Inputs.map((e, i) => ingredient(e, `Input ${i + 1}`));
	const output = ingredient(r.Output, "Output");
	const profession = r.Profession == null || r.Profession === "" ? null : r.Profession;
	if (profession !== null && !PROFESSIONS.includes(profession)) throw new Error("unknown profession");
	const description = validText(r.Description, "Description", true);

	const out = ["\t{", `\t\tId = ${quote(r.Id)},`, `\t\tName = ${quote(name)},`, `\t\tTier = ${tier},`];
	const inline = `\t\tInputs = { ${inputs.join(", ")} },`;
	if (inline.replace(/\t/g, "    ").length <= MAX_LINE) {
		out.push(inline);
	} else {
		out.push("\t\tInputs = {", ...inputs.map((e) => `\t\t\t${e},`), "\t\t},");
	}
	out.push(`\t\tOutput = ${output},`);
	if (profession) {
		out.push(`\t\tProfession = ${quote(profession)},`);
		out.push(`\t\tLevel = ${int(r.Level ?? 1, 1, MAX_LEVEL, "Level")},`);
	}
	if (description) out.push(`\t\tDescription = ${quote(description)},`);
	out.push("\t},");
	return out;
}

function create(recipe, takenIds) {
	if (!recipe || typeof recipe !== "object") throw new Error("bad request");
	const taken = new Set([...listedIds(), ...(Array.isArray(takenIds) ? takenIds : [])]);
	if (taken.has(recipe.Id)) throw new Error(`Id ${recipe.Id} already exists`);
	const block = recipeLines(recipe);
	const { lines, eol } = readFile();
	const [, end] = listRange(lines);
	lines.splice(end, 0, ...block);
	fs.writeFileSync(FILE, lines.join(eol));
	return { id: recipe.Id };
}

function remove(id) {
	if (typeof id !== "string" || !IDENT.test(id)) throw new Error("bad id");
	const { lines, eol } = readFile();
	const [from, to] = listRange(lines);
	const idLine = lines.findIndex((l, i) => i >= from && i < to && l === `\t\tId = ${quote(id)},`);
	if (idLine < 0) throw new Error(`${id} is not in PROFESSION_RECIPES (generated recipes live in EquipmentData)`);
	let first = idLine;
	while (first > from && lines[first] !== "\t{") first--;
	let last = idLine;
	while (last < to && lines[last] !== "\t},") last++;
	if (lines[first] !== "\t{" || lines[last] !== "\t},") throw new Error(`${id}: unexpected layout; edit by hand`);
	lines.splice(first, last - first + 1);
	fs.writeFileSync(FILE, lines.join(eol));
	return { id };
}

function send(res, status, body) {
	res.writeHead(status, { "Content-Type": "application/json" });
	res.end(JSON.stringify(body));
}

http.createServer((req, res) => {
	if (req.url !== "/recipes") return send(res, 404, { error: "not found" });
	if (req.method === "GET") {
		try {
			return send(res, 200, { listed: listedIds() });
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
			let result;
			if (msg.action === "create") result = create(msg.recipe, msg.taken);
			else if (msg.action === "delete") result = remove(msg.id);
			else throw new Error("unknown action");
			console.log(`${msg.action} ${result.id}`);
			send(res, 200, result);
		} catch (err) {
			send(res, 400, { error: String(err.message || err) });
		}
	});
}).listen(PORT, "127.0.0.1", () => {
	console.log(`Colonies recipes bridge on http://127.0.0.1:${PORT}/recipes (${listedIds().length} listed recipes)`);
});
