/*
================================================================================
 RODAR PAINEL NO NODE - KIT DE INVENTARIO
 Executa o JavaScript de um painel (gerado ou modelo) com um DOM minimo e
 devolve, em JSON, o que a tela mostraria. Usado por testar_regras.ps1.

 Uso:
   node ferramentas\rodar_painel_node.js <painel.html> [--carregar <pasta>]
================================================================================
*/
'use strict';
const fs = require('fs'), path = require('path'), vm = require('vm');

const args = process.argv.slice(2);
const arquivo = args[0];
const iCarregar = args.indexOf('--carregar');
const pastaCarregar = iCarregar >= 0 ? args[iCarregar + 1] : null;
if (!arquivo) { console.error('Uso: node rodar_painel_node.js <painel.html> [--carregar <pasta>]'); process.exit(2); }

const html = fs.readFileSync(arquivo, 'utf8');
const scripts = {};
for (const m of html.matchAll(/<script([^>]*)>([\s\S]*?)<\/script>/g)) {
  const id = (m[1].match(/\bid="([^"]+)"/) || [])[1];
  if (id) scripts[id] = m[2];
  else if (/^\s*'use strict';/.test(m[2])) scripts.__main = m[2];
}
if (!scripts.__main) { console.error('bloco <script> principal nao localizado'); process.exit(2); }

const classesIniciais = {};
for (const m of html.matchAll(/<[a-z]+\b[^>]*\bid="([^"]+)"[^>]*>/gi)) {
  const c = (m[0].match(/\bclass="([^"]*)"/) || [])[1];
  classesIniciais[m[1]] = new Set((c || '').split(/\s+/).filter(Boolean));
}

const els = {};
function el(id) {
  if (!els[id]) {
    const cls = classesIniciais[id] ? new Set(classesIniciais[id]) : new Set();
    els[id] = {
      id, textContent: id in scripts ? scripts[id] : '', innerHTML: '', value: '',
      options: [{ textContent: '' }], style: { setProperty() {} }, dataset: {},
      classList: { add: c => cls.add(c), remove: c => cls.delete(c), toggle: (c, f) => (f ?? !cls.has(c)) ? cls.add(c) : cls.delete(c), contains: c => cls.has(c) },
      _cls: cls,
      addEventListener() {}, setAttribute() {}, getAttribute() { return null; },
      querySelectorAll() { return []; }, querySelector() { return null; }, appendChild() {}, click() {}
    };
  }
  return els[id];
}
const document = {
  title: '',
  documentElement: { style: { setProperty() {} } },
  getElementById: el, querySelectorAll: () => [], querySelector: () => null,
  addEventListener() {}, createElement: () => el('__tmp')
};
const ctx = {
  document, console, setTimeout, Date, Map, Set, JSON, Math, Promise,
  URL: { createObjectURL() { return ''; }, revokeObjectURL() {} }, Blob: function () {}
};
vm.createContext(ctx);

(async () => {
  let erroScript = null;
  try {
    vm.runInContext(scripts.__main + '\n;globalThis.__R = () => ({ MAQ, ALE });\n;globalThis.__carregar = carregar;', ctx, { filename: 'painel.js' });
    if (pastaCarregar) {
      const files = fs.readdirSync(pastaCarregar).filter(f => /\.json$/i.test(f)).map(f => ({
        name: f, text: async () => fs.readFileSync(path.join(pastaCarregar, f), 'utf8')
      }));
      await ctx.__carregar(files);
    }
  } catch (e) { erroScript = e.message; }

  const R = ctx.__R ? ctx.__R() : { MAQ: [], ALE: [] };
  const loadMsg = els.loadMsg ? els.loadMsg.innerHTML : '';
  const app = els.app;
  console.log(JSON.stringify({
    erroScript,
    erroNaTela: /class="bad"/.test(loadMsg) ? loadMsg.replace(/<[^>]+>/g, '') : null,
    appVisivel: !!app && !app._cls.has('hide'),
    equipamentos: R.MAQ.length,
    kpis: ['kTotal', 'kAcao', 'kSemAv', 'kSemId', 'kSemAvLbl'].reduce((o, k) => (o[k] = els[k] ? els[k].textContent : null, o), {}),
    pendencias: R.ALE.map(a => ({ serie: a.serial, id: a.id || '?', sev: a.sev, tipo: a.tipo, msg: a.det || '' }))
  }));
})();
