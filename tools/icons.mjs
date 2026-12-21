import fs from 'node:fs';
const dir = process.argv[2], names = 'mic x copy share-2 wand-sparkles undo-2 settings check chevron-left chevron-right users list-todo book-a plus trash-2 play pause download upload calendar-plus search reply rotate-cw circle-help lock cloud smartphone sparkles external-link audio-lines eye keyboard key-round square'.split(' ');
const out = names.map(n => { const s = fs.readFileSync(`${dir}/${n}.svg`, 'utf8'); return `  '${n}': '${s.replace(/<!--.*?-->/gs, '').replace(/<svg[\s\S]*?>/, '').replace('</svg>', '').replace(/\s+/g, ' ').trim()}',`; });
fs.writeFileSync('js/icons.js', `// Icons from Lucide (ISC licence, lucide.dev).\nconst P = {\n${out.join('\n')}\n};\nexport const icon = n => \`<svg viewBox="0 0 24 24" aria-hidden="true">\${P[n]}</svg>\`;\n`);
