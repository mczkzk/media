// Prints the measurements of compare/run.sh side by side.
const fs = require('fs'), path = require('path');
const at = (list, part) => [...list].sort((a, b) => a - b)[Math.min(list.length - 1, Math.floor(list.length * part))];
const ms = (x) => x.toFixed(0).padStart(5);
const folder = process.argv[2];
for (const file of fs.readdirSync(folder).filter((f) => f.endsWith('.json')).sort()) {
  const text = fs.readFileSync(path.join(folder, file), 'utf8').trim();
  if (!text.startsWith('{')) { console.log(file, text || 'FAILED: nothing measured'); process.exitCode = 1; continue; }
  const r = JSON.parse(text);
  console.log(`== ${file}`);
  if (r.jumps.length) console.log(`jumps, until all photos are there (ms): median ${ms(at(r.jumps, 0.5))}  longest ${ms(Math.max(...r.jumps))}`);
  for (const s of r.scrolls) {
    const gray = s.lacking.reduce((a, b) => a + b, 0) / s.lacking.length;
    const period = at(s.intervals, 0.5);
    console.log(`scroll ${String(s.speed).padStart(5)}/s: frame median ${period.toFixed(1)}  95% ${at(s.intervals, 0.95).toFixed(1)}  longest ${Math.max(...s.intervals).toFixed(1)} ms,` +
      `  frames ${s.intervals.length}, late ${s.intervals.filter((i) => i > period * 1.5).length}, photos missing ${(gray * 100).toFixed(1)}%`);
  }
  for (const t of r.turns) console.log(`${t.kind}: open ${ms(t.times[0])}, turn median ${ms(at(t.times.slice(1), 0.5))}  longest ${ms(Math.max(...t.times.slice(1)))} ms   ${t.first}`);
}
