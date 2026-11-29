// Vygeneruje lib/theme/tokens.g.dart z globals.css a lib/theme.ts starého Classmate (classmate-for-selfhosting/full).
// Použití: node tool/gen_theme.mjs [cesta ke classmate-selfhost/full]
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.dirname(path.dirname(fileURLToPath(import.meta.url)));
const web = path.resolve(process.argv[2] ?? path.join(root, "..", "classmate-selfhost", "full"));
const css = fs.readFileSync(path.join(web, "src/app/globals.css"), "utf8");
const themeTs = fs.readFileSync(path.join(web, "src/lib/theme.ts"), "utf8");

const rootBlock = /:root\s*\{([\s\S]*?)\n\}/.exec(css)[1];
const camel = (s) => s.replace(/-([a-z0-9])/g, (_, c) => c.toUpperCase());

function dartColor(v) {
  v = v.trim();
  let m = /^#([0-9a-f]{6})$/i.exec(v);
  if (m) return `Color(0xFF${m[1].toUpperCase()})`;
  m = /^rgba?\(\s*(\d+),\s*(\d+),\s*(\d+)(?:,\s*([\d.]+))?\s*\)$/.exec(v);
  if (m) {
    const a = Math.round((m[4] === undefined ? 1 : Number(m[4])) * 255);
    const hex = [a, m[1], m[2], m[3]].map((n) => Number(n).toString(16).padStart(2, "0")).join("").toUpperCase();
    return `Color(0x${hex})`;
  }
  return null;
}

/** rozdělí "a, b" na nejvyšší úrovni (mimo závorky) */
function splitTop(s) {
  let depth = 0, cur = "", out = [];
  for (const ch of s) {
    if (ch === "(") depth++;
    if (ch === ")") depth--;
    if (ch === "," && depth === 0) { out.push(cur); cur = ""; } else cur += ch;
  }
  out.push(cur);
  return out.map((x) => x.trim());
}

const colors = [];
const shadows = [];
let radius = 22;
for (const m of rootBlock.matchAll(/--([a-z0-9-]+):\s*([^;]+);/g)) {
  const [, name, value] = m;
  if (name === "radius") { radius = parseFloat(value); continue; }
  const ld = /^light-dark\(([\s\S]*)\)$/.exec(value.trim());
  if (!ld) continue;
  const [l, d] = splitTop(ld[1]);
  if (name === "shadow") { shadows.push({ l, d }); continue; }
  const lc = dartColor(l), dc = dartColor(d);
  if (lc && dc) colors.push({ name: camel(name), l: lc, d: dc });
}

// barevné motivy (akcenty)
const accents = [];
for (const m of themeTs.matchAll(/\{ id: "(\w+)", name: "([^"]+)", light: \[([^\]]+)\], dark: \[([^\]]+)\] \}/g)) {
  const l = m[3].split(",").map((x) => dartColor(x.replace(/"/g, "")));
  const d = m[4].split(",").map((x) => dartColor(x.replace(/"/g, "")));
  accents.push({ id: m[1], name: m[2], l, d });
}

const field = (c) => `  final Color ${c.name};`;
const out = `// VYGENEROVÁNO nástrojem tool/gen_theme.mjs z globals.css a lib/theme.ts starého Classmate. Neupravovat ručně.
// ignore_for_file: constant_identifier_names
import 'package:flutter/painting.dart';

/// Barvy jednoho motivu (světlý nebo tmavý) – odpovídají CSS proměnným v :root.
class CmColors {
  const CmColors({
${colors.map((c) => `    required this.${c.name},`).join("\n")}
  });

${colors.map(field).join("\n")}

  CmColors withAccent(CmAccentShade a) => CmColors(
${colors.map((c) => `        ${c.name}: ${c.name === "accent" ? "a.color" : c.name === "accentInk" ? "a.ink" : c.name === "accentSoft" ? "a.soft" : c.name},`).join("\n")}
      );
}

const cmLight = CmColors(
${colors.map((c) => `  ${c.name}: ${c.l},`).join("\n")}
);

const cmDark = CmColors(
${colors.map((c) => `  ${c.name}: ${c.d},`).join("\n")}
);

/// --radius
const double cmRadius = ${radius};

/// --shadow (světlý motiv; tmavý je bez stínu)
const List<BoxShadow> cmShadowLight = [BoxShadow(color: Color(0x0A000000), offset: Offset(0, 1), blurRadius: 2)];
const List<BoxShadow> cmShadowDark = [];

class CmAccentShade {
  const CmAccentShade(this.color, this.ink, this.soft);
  final Color color;
  final Color ink;
  final Color soft;
}

class CmAccent {
  const CmAccent(this.id, this.name, this.light, this.dark);
  final String id;
  final String name;
  final CmAccentShade light;
  final CmAccentShade dark;
}

const List<CmAccent> cmAccents = [
${accents.map((a) => `  CmAccent('${a.id}', '${a.name}', CmAccentShade(${a.l.join(", ")}), CmAccentShade(${a.d.join(", ")})),`).join("\n")}
];
`;

const dest = path.join(root, "lib/theme/tokens.g.dart");
fs.mkdirSync(path.dirname(dest), { recursive: true });
fs.writeFileSync(dest, out);
console.log(`tokens.g.dart: ${colors.length} barev, ${accents.length} motivů, radius ${radius}`);
