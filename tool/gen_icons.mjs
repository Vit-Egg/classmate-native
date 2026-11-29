// Vytáhne ikony z components/Icon.tsx starého Classmate do assets/icons/<název>.svg a lib/theme/icons.g.dart.
// Použití: node tool/gen_icons.mjs [cesta ke classmate-selfhost/full]
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.dirname(path.dirname(fileURLToPath(import.meta.url)));
const web = path.resolve(process.argv[2] ?? path.join(root, "..", "classmate-selfhost", "full"));
const src = fs.readFileSync(path.join(web, "src/components/Icon.tsx"), "utf8");

const body = /const paths[^=]*=\s*\{([\s\S]*?)\n\};/.exec(src)[1];
const parts = body.split(/\n(?=  "?[a-zA-Z0-9_-]+"?: )/);
const outDir = path.join(root, "assets/icons");
fs.rmSync(outDir, { recursive: true, force: true });
fs.mkdirSync(outDir, { recursive: true });

const names = [];
for (const p of parts) {
  const m = /^\s*"?([a-zA-Z0-9_-]+)"?:\s*([\s\S]*?),?\s*$/.exec(p);
  if (!m) continue;
  const [, name, jsx] = m;
  const inner = jsx
    .replace(/^\(\s*/, "").replace(/\s*\)$/, "")
    .replace(/<>|<\/>/g, "")
    .replace(/\b([a-z]+)([A-Z][a-z]+)=/g, (_, a, b) => `${a}-${b.toLowerCase()}=`)
    .trim();
  if (/[{}]/.test(inner)) throw new Error(`Ikona ${name} obsahuje výraz JSX – uprav generátor.`);
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">${inner.replace(/\s*\n\s*/g, "")}</svg>\n`;
  fs.writeFileSync(path.join(outDir, `${name}.svg`), svg);
  names.push(name);
}

const dart = `// VYGENEROVÁNO nástrojem tool/gen_icons.mjs z components/Icon.tsx starého Classmate. Neupravovat ručně.
/// Názvy ikon (soubory assets/icons/NÁZEV.svg) – stejné jako v Icon.tsx na webu.
abstract final class CmIcons {
${names.map((n) => `  static const ${n.replace(/-([a-z])/g, (_, c) => c.toUpperCase())} = '${n}';`).join("\n")}

  static const all = <String>[${names.map((n) => `'${n}'`).join(", ")}];
}
`;
fs.mkdirSync(path.join(root, "lib/theme"), { recursive: true });
fs.writeFileSync(path.join(root, "lib/theme/icons.g.dart"), dart);
console.log(`ikony: ${names.length}`);
