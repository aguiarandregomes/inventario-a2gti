/*
================================================================================
 GERAR SINTETICOS - KIT DE INVENTARIO
 Cria variantes sinteticas a partir de uma fixture JA ANONIMIZADA, para cobrir
 casos que a coleta real nao trouxe. Cada variante = uma base + UMA alteracao.

 Uso:
   node ferramentas\gerar_sinteticos.js exemplos
================================================================================
*/
'use strict';
const fs = require('fs'), path = require('path');
const dir = process.argv[2];
if (!dir) { console.error('Uso: node gerar_sinteticos.js <pasta das fixtures>'); process.exit(2); }

const ler = f => JSON.parse(fs.readFileSync(path.join(dir, f), 'utf8'));
const base = ler('INV_NOTE-TESTE-04_TESTE00004_20260821.json');
if (!/^NOTE-TESTE-/.test(base.Equipamento.Hostname) || /@(?!exemplo\.)/.test(JSON.stringify(base)))
  throw new Error('a base nao parece anonimizada; abortado');

const arr = v => v == null ? [] : (Array.isArray(v) ? v : [v]);

function derivar(host, serie, email) {
  const ant = [[base.Equipamento.Hostname, host], [base.Equipamento.NumeroSerie, serie]];
  if (/@/.test(base.Identidade.UsuarioProvavel)) ant.push([base.Identidade.UsuarioProvavel, email]);
  const re = new RegExp(ant.map(([a]) => a.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('|'), 'gi');
  const mapa = new Map(ant.map(([a, b]) => [a.toLowerCase(), b]));
  const anda = v => typeof v === 'string' ? v.replace(re, m => mapa.get(m.toLowerCase()))
    : Array.isArray(v) ? v.map(anda)
    : (v && typeof v === 'object') ? Object.fromEntries(Object.entries(v).map(([k, x]) => [k, anda(x)])) : v;
  const j = anda(JSON.parse(JSON.stringify(base)));
  j.Identidade.OneDrivePessoal = '';
  return j;
}

function elevar(j) {
  j.ColetaAdmin = true;
  j.Seguranca.BitLocker = [{ Volume: 'C:', Status: 'FullyEncrypted', Protecao: 'On', Metodo: 'XtsAes128', PctCifrado: 100 }];
  j.Seguranca.TPMPresente = true;
  j.Seguranca.TPMVersao = '2.0, 0, 1.16';
  j.Seguranca.SecureBoot = true;
  j.Hardware.Bateria = {
    Presente: true, CapacidadeProjmWh: 50000, CapacidadeAtualmWh: 46200,
    SaudePct: 92.4, CargaAtualPct: j.Hardware.Bateria.CargaAtualPct, CiclosAprox: 'N/D'
  };
  return j;
}

const n = i => 'SINTETICO' + String(i).padStart(2, '0');
const em = i => `usuario.sintetico${String(i).padStart(2, '0')}@exemplo.local`;
const nova = (host, i) => derivar(host, n(i), em(i));

const variantes = [];
const v = (caso, j) => variantes.push({ caso, j });

v('conforme', nova('SINT-CONFORME', 1));
{ const j = nova('SINT-DISCO', 2);
  arr(j.Hardware.Discos)[0].Saude = 'Warning'; v('disco Warning', j); }
{ const j = nova('SINT-VOLDUP', 3);
  const vs = arr(j.Hardware.Volumes), c = vs.find(x => x.Letra === 'C:');
  for (const letra of ['G:', 'H:']) vs.push(Object.assign(JSON.parse(JSON.stringify(c)), { Letra: letra, Duplicata: true }));
  j.Hardware.Volumes = vs; v('volumes duplicados', j); }
{ const j = nova('SINT-UNHEALTHY', 4);
  arr(j.Hardware.Discos)[0].Saude = 'Unhealthy'; v('disco Unhealthy', j); }
{ const j = nova('SINT-ATIV-ND', 5);
  j.SistemaOperacional.Ativacao = 'N/D'; v('ativacao N/D', j); }
{ const j = nova('SINT-NAOLIC', 6);
  j.SistemaOperacional.Ativacao = 'Nao licenciado'; v('nao licenciado', j); }

v('conforme elevada', elevar(nova('SINT-CONF-ADM', 7)));
{ const j = elevar(nova('SINT-BL-UNKNOWN', 8));
  j.Seguranca.BitLocker[0].Protecao = 'Unknown'; v('BitLocker Unknown', j); }
{ const j = elevar(nova('SINT-BAT-INT', 9));
  j.Hardware.Bateria.CapacidadeAtualmWh = 32500; j.Hardware.Bateria.SaudePct = 65; v('bateria 65 (inteiro)', j); }
{ const j = elevar(nova('SINT-BAT-DEC', 10));
  j.Hardware.Bateria.CapacidadeAtualmWh = 32650; j.Hardware.Bateria.SaudePct = 65.3; v('bateria 65,3 (decimal)', j); }
{ const j = elevar(nova('SINT-TPM', 11));
  j.Seguranca.TPMPresente = false; v('TPM desabilitado', j); }
{ const j = nova('SINT-SEM-AV', 12);
  j.Seguranca.Antivirus = [];
  if (j.Seguranca.AgentesEndpoint) j.Seguranca.AgentesEndpoint = arr(j.Seguranca.AgentesEndpoint).filter(x => !/kaspersky/i.test(String(x)));
  delete j.Seguranca.KasperskyPresente;
  if (j.Software && Array.isArray(j.Software.Lista)) {
    j.Software.Lista = j.Software.Lista.filter(s => !/kaspersky/i.test(String((s && s.Nome) || '')));
    j.Software.Total = j.Software.Lista.length;
  }
  if (Array.isArray(j.SoftwareRelevante)) {
    j.SoftwareRelevante = j.SoftwareRelevante.filter(c => !/kaspersky/i.test(String((c && c.Categoria) || '')));
  }
  v('sem antivirus', j); }

for (const { caso, j } of variantes) {
  const data = j.ColetaData.slice(0, 10).replace(/-/g, '');
  const nome = `INV_${j.Equipamento.Hostname}_${j.Equipamento.NumeroSerie}_${data}.json`;
  fs.writeFileSync(path.join(dir, nome), JSON.stringify(j, null, 2), 'utf8');
  console.log(`${caso.padEnd(24)} ${nome}`);
}
