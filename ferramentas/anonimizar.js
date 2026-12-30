/*
================================================================================
 ANONIMIZAR - KIT DE INVENTARIO
 Gera fixtures anonimizados a partir dos INV_*.json reais (LGPD).

 Uso:
   node ferramentas\anonimizar.js <pasta com INV_*.json reais> <pasta destino>

 Camada 1: campos conhecidos recebem valor sintetico consistente por maquina.
 Camada 2: todo valor sensivel coletado dos originais e substituido em QUALQUER
           string (rotulo de volume do OneDrive, ContasOffice[].Tipo, caminhos
           de pasta e ate nome de programa na lista de software).
 Camada 3: verificacao de vazamento sobre o texto final. Falha => nada e gravado.

 Nunca imprime valores reais: so contagens. Nao substitui uma varredura
 independente do resultado antes de commitar (ver exemplos\LEIA-ME.md).
================================================================================
*/
'use strict';
const fs = require('fs'), path = require('path');
const [, , origem, destino] = process.argv;
if (!origem || !destino) {
  console.error('Uso: node anonimizar.js <pasta origem> <pasta destino>'); process.exit(2);
}
if (path.resolve(origem).toLowerCase() === path.resolve(destino).toLowerCase()) {
  console.error('Origem e destino iguais: os reais ficariam misturados aos anonimizados.'); process.exit(2);
}

const ler = f => JSON.parse(fs.readFileSync(path.join(origem, f), 'utf8').replace(/^\uFEFF/, ''));
const arquivos = fs.readdirSync(origem).filter(f => /^INV_.*\.json$/i.test(f)).sort();
const docs = arquivos.map(f => ({ f, j: ler(f) }));
const arr = v => v == null ? [] : (Array.isArray(v) ? v : [v]);
const pad = (n, w = 2) => String(n).padStart(w, '0');

const chaves = [...new Set(docs.map(d => (d.j.Equipamento.NumeroSerie || d.j.Equipamento.Hostname).trim().toUpperCase()))].sort();
const numDe = d => chaves.indexOf((d.j.Equipamento.NumeroSerie || d.j.Equipamento.Hostname).trim().toUpperCase()) + 1;

const subst = new Map();
const PRESERVAR = /^(administrador|administrator|public|default|defaultaccount|convidado|guest|workgroup)$/i;
const reg = (real, fake) => {
  const r = String(real || '').trim();
  if (r.length < 3 || PRESERVAR.test(r)) return;
  if (!subst.has(r.toLowerCase())) subst.set(r.toLowerCase(), typeof fake === 'function' ? fake() : fake);
};
const RE_EMAIL = /[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g;
const RE_MAC   = /\b([0-9A-F]{2})([:-])(?:[0-9A-F]{2}\2){4}[0-9A-F]{2}\b/gi;
const RE_GUID  = /\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b/gi;

let nEmail = 0, nPessoal = 0, nPessoa = 0, nGuid = 0, nMac = 0, nIp = 0, nVol = 0;
const todasStrings = (v, out = []) => {
  if (typeof v === 'string') out.push(v);
  else if (v && typeof v === 'object') for (const x of Object.values(v)) todasStrings(x, out);
  return out;
};

for (const d of docs) {
  const j = d.j, n = pad(numDe(d)), id = j.Identidade || {}, eq = j.Equipamento;
  reg(eq.Hostname, `NOTE-TESTE-${n}`);
  reg(eq.NumeroSerie, `TESTE000${n}`);
  if ((eq.PatrimonioBIOS || '').trim()) reg(eq.PatrimonioBIOS, `PATRIM-TESTE-${n}`);

  // organizacao / tenant tambem sao anonimizados para evitar vazamento da empresa
  if ((id.Organizacao || '').trim()) reg(id.Organizacao, 'EMPRESA TESTE');
  if ((((j.Rede || {}).IngressoEntra || {}).Tenant || '').trim()) reg(j.Rede.IngressoEntra.Tenant, 'EMPRESA TESTE');

  for (const e of String(id.OneDrivePessoal || '').match(RE_EMAIL) || [])
    reg(e, () => `pessoal.teste${pad(++nPessoal)}@exemplo.com`);
  for (const s of todasStrings(j))
    for (const e of s.match(RE_EMAIL) || []) reg(e, () => `usuario.teste${pad(++nEmail)}@exemplo.local`);

  const nomes = [id.NomeProvavel, (j.Usuario || {}).NomeExibicao,
                 ...arr(id.ContasOffice).map(c => c.Nome)].filter(x => x && !PRESERVAR.test(x.trim()));
  for (const nm of nomes) {
    if (subst.has(nm.trim().toLowerCase())) continue;
    const k = pad(++nPessoa);
    reg(nm, `Usuario Teste ${k}`);
    for (const p of nm.split(/[\s.]+/)) if (p.length >= 3) reg(p, `Teste${k}`);
  }
  const login = String((j.Usuario || {}).UsuarioLogado || '');
  const contas = [...String((j.Usuario || {}).PerfisLocais || '').split(/;\s*/),
                  ...arr((j.Seguranca || {}).AdminsLocais), login.split('\\').pop()];
  for (const c of contas) reg(c, `conta.teste${n}`);
  for (const s of todasStrings(j)) for (const e of s.match(RE_EMAIL) || []) {
    const local = e.split('@')[0];
    if (local.length >= 4) reg(local, subst.get(e.toLowerCase()).split('@')[0]);
  }
  for (const s of todasStrings(j)) {
    for (const g of s.match(RE_GUID) || []) reg(g, () => `00000000-0000-0000-0000-${pad(++nGuid, 12)}`);
    for (const m of s.match(RE_MAC) || []) reg(m, () => ['00','00','00','00','00',pad(++nMac)].join(m.charAt(2)));
  }
  for (const a of arr((j.Rede || {}).Adaptadores)) {
    for (const ip of String(a.Gateway || '').split(/[;,\s|]+/)) if (/^\d+\.\d+\.\d+\.\d+$/.test(ip)) reg(ip, '10.0.0.1');
    for (const ip of String(a.IPs || '').split(/[;,\s|]+/)) if (/^\d+\.\d+\.\d+\.\d+$/.test(ip)) reg(ip, () => `10.0.0.${++nIp % 250 + 2}`);
  }
  for (const v of arr((j.Hardware || {}).Volumes)) if (v.Serial) reg(v.Serial, () => `VOLT${pad(++nVol, 4)}`);
}

const ordem = [...subst.keys()].sort((a, b) => b.length - a.length);
const escRe = s => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const RE_TUDO = new RegExp('(?<![A-Za-z0-9])(?:' + ordem.map(escRe).join('|') + ')(?![A-Za-z0-9])', 'gi');
const trocar = s => s.replace(RE_TUDO, m => subst.get(m.toLowerCase()));
const anda = v => typeof v === 'string' ? trocar(v)
  : Array.isArray(v) ? v.map(anda)
  : (v && typeof v === 'object') ? Object.fromEntries(Object.entries(v).map(([k, x]) => [k, anda(x)])) : v;

const saidas = docs.map(d => {
  const j = anda(JSON.parse(JSON.stringify(d.j)));
  const n = pad(numDe(d));
  const data = (d.f.match(/_(\d{8})\.json$/i) || [])[1] || 'SEMDATA';
  return { nome: `INV_NOTE-TESTE-${n}_TESTE000${n}_${data}.json`, j, origem: d };
});

const vazamentos = [];
for (const s of saidas) {
  const texto = JSON.stringify(s.j);
  for (const real of ordem) {
    const re = real.length < 5 ? new RegExp('(?<![A-Za-z0-9])' + escRe(real) + '(?![A-Za-z0-9])', 'i')
                               : new RegExp(escRe(real), 'i');
    if (re.test(texto)) vazamentos.push(`${s.nome}: valor real remanescente (${real.length} caracteres)`);
  }
  for (const e of texto.match(RE_EMAIL) || [])
    if (!/@exemplo\.(local|com)$/i.test(e)) vazamentos.push(`${s.nome}: e-mail fora do dominio de teste`);
  for (const m of texto.match(RE_MAC) || [])
    if (!/^00[:-]00[:-]00[:-]00[:-]00/.test(m)) vazamentos.push(`${s.nome}: MAC nao anonimizado`);
  for (const g of texto.match(RE_GUID) || [])
    if (!/^00000000-0000-0000-0000-/.test(g)) vazamentos.push(`${s.nome}: GUID nao anonimizado`);
}

console.log(JSON.stringify({
  valoresSubstituidos: subst.size,
  porClasse: { emails: nEmail + nPessoal, pessoas: nPessoa, guids: nGuid, macs: nMac, ips: nIp, volumes: nVol },
  vazamentos: vazamentos.length ? vazamentos : 'nenhum'
}, null, 2));
if (vazamentos.length) { console.error('ABORTADO: nada foi gravado.'); process.exit(1); }

fs.mkdirSync(destino, { recursive: true });
for (const s of saidas) fs.writeFileSync(path.join(destino, s.nome), JSON.stringify(s.j, null, 2), 'utf8');
console.log('gravados:\n  ' + saidas.map(s => s.nome).join('\n  '));
