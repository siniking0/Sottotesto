// Tiene da parte un po' di limite settimanale. Cambia questo numero per tenerne di piu' o di meno.
const DA_PARTE = 3;

import { readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const file = join(tmpdir(), "unr-consumo.json");
const read = () => { try { return JSON.parse(readFileSync(file, "utf8")); } catch { return {}; } };
let input = {};
try { input = JSON.parse(readFileSync(0, "utf8")); } catch {}

if (process.argv[2] === "riga") {
  // La riga in basso di Claude Code: riceve il consumo e lo salva per il controllo.
  const w = input.rate_limits?.seven_day;
  if (typeof w?.used_percentage === "number") {
    const old = read();
    const same = old.reset === w.resets_at;
    writeFileSync(file, JSON.stringify({ used: w.used_percentage, reset: w.resets_at, extra: same ? old.extra ?? 0 : 0 }));
    console.log(`Settimana: usato ${Math.round(w.used_percentage)}%  ·  mi fermo al ${100 - DA_PARTE}%`);
  } else console.log("Settimana: consumo non ancora noto");
} else {
  const s = read();
  const valid = typeof s.used === "number" && (!s.reset || s.reset * 1000 > Date.now());
  if (valid && s.used >= 100 - DA_PARTE) {
    s.extra = (s.extra ?? 0) + 1;
    try { writeFileSync(file, JSON.stringify(s)); } catch {}
    const cmd = String(input.tool_input?.command ?? "").trim();
    // Resta permesso solo salvare il lavoro, per poche volte.
    const save = /^git (add|commit|status)\b[^;&|`$<>\n]*$/.test(cmd) && s.extra <= 8;
    if (!save) {
      const why = `Restano circa ${Math.max(0, Math.round(100 - s.used))}% del limite settimanale: Sinisa li tiene da parte. Salva con git add e git commit, uno alla volta, poi fermati.`;
      const out = { hookSpecificOutput: { hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: why } };
      if (s.extra > 8) { out.continue = false; out.stopReason = why; }
      console.log(JSON.stringify(out));
    }
  }
}
