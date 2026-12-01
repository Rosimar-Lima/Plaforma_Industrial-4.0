'use strict';

// Diagnóstico somente leitura: conecta no ADS, lê o runtime e os símbolos
// configurados e imprime os valores. Não publica telemetria no backend e não
// escreve nenhum símbolo no CLP.

const fs = require('node:fs');
const path = require('node:path');
const { Client } = require('ads-client');
const { loadConfig } = require('../src/config');

function argumento(nome, padrao) {
  const indice = process.argv.indexOf(nome);
  return indice >= 0 && process.argv[indice + 1] ? process.argv[indice + 1] : padrao;
}

function valorDaLeitura(resultado) {
  if (resultado && typeof resultado === 'object' && Object.hasOwn(resultado, 'value')) {
    return resultado.value;
  }
  return resultado;
}

async function main() {
  const config = loadConfig();
  const ams = argumento('--ams', config.ads.targetAmsNetId);
  const porta = Number(argumento('--port', config.ads.targetAdsPort));
  const timeout = Number(argumento('--timeout', config.ads.timeoutMs));
  const overrideSymbolsFile = argumento('--symbols', null);
  let simbolos = config.symbols;
  let origemSimbolos = config.symbolsFile || config.propertiesFile;
  if (overrideSymbolsFile) {
    origemSimbolos = path.resolve(overrideSymbolsFile);
    const configuracao = JSON.parse(fs.readFileSync(origemSimbolos, 'utf8'));
    simbolos = configuracao.symbols ?? configuracao;
  }

  console.log(`[diagnostico] alvo ADS ${ams}:${porta}`);
  if (config.ads.routeIp) {
    console.log(`[diagnostico] IP associado à rota ADS (referência): ${config.ads.routeIp}`);
  }
  console.log(`[diagnostico] mapa ${origemSimbolos}`);

  const client = new Client({
    targetAmsNetId: ams,
    targetAdsPort: porta,
    timeoutDelay: timeout,
    autoReconnect: false,
  });

  client.on('connectionLost', () => {
    console.warn('[diagnostico] conexão perdida');
  });

  try {
    await client.connect();
    console.log('[diagnostico] conectado');

    try {
      const runtime = await client.readPlcRuntimeState();
      console.log('[diagnostico] runtime:', JSON.stringify(runtime));
    } catch (error) {
      console.warn(`[diagnostico] runtime indisponível: ${error.message}`);
    }

    await client.cacheSymbols();
    await client.cacheDataTypes();
    console.log(`[diagnostico] cache carregado (${Object.keys(simbolos).length} símbolos)`);

    for (const [chave, simbolo] of Object.entries(simbolos)) {
      try {
        const resultado = await client.readValue(simbolo);
        console.log(
          `${chave.padEnd(18)} ${String(simbolo).padEnd(30)} ${JSON.stringify(valorDaLeitura(resultado))}`
        );
      } catch (error) {
        console.error(
          `${chave.padEnd(18)} ${String(simbolo).padEnd(30)} ERRO: ${error.message}`
        );
      }
    }
  } catch (error) {
    console.error(`[diagnostico] falha: ${error.message}`);
    process.exitCode = 1;
  } finally {
    try {
      await client.disconnect();
    } catch {
      // conexão já encerrada
    }
  }
}

void main();
