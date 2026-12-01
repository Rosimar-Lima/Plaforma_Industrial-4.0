'use strict';

const fs = require('node:fs');
const path = require('node:path');

const DEFAULT_PROPERTIES_FILE = path.resolve(__dirname, '../plc-properties.json');
const DEFAULT_MODBUS_FILE = path.resolve(__dirname, '../modbus.config.json');
const PROTOCOLS = Object.freeze(['ads', 'opcua', 'modbus', 'simulator']);

function readJson(file) {
  return JSON.parse(fs.readFileSync(file, 'utf8'));
}

function resolveProfilePath(file, profileFile) {
  if (path.isAbsolute(file)) return file;
  return path.resolve(path.dirname(profileFile), file);
}

function toNumber(value, fallback, label) {
  if (value === undefined || value === null || value === '') return fallback;
  const number = Number(value);
  if (!Number.isFinite(number)) throw new Error(`${label} inválido: ${value}`);
  return number;
}

function toBoolean(value, fallback) {
  if (value === undefined || value === null || value === '') return fallback;
  if (typeof value === 'boolean') return value;
  return ['1', 'true', 'yes', 'on'].includes(String(value).toLowerCase());
}

function loadConfig(env = process.env) {
  const propertiesFile = env.GATEWAY_PROPERTIES_FILE
    ? path.resolve(env.GATEWAY_PROPERTIES_FILE)
    : DEFAULT_PROPERTIES_FILE;
  const properties = readJson(propertiesFile);
  const protocol = String(env.INDUSTRIAL_PROTOCOL || properties.protocol || 'ads').toLowerCase();
  if (!PROTOCOLS.includes(protocol)) {
    throw new Error(
      `INDUSTRIAL_PROTOCOL inválido: ${protocol} (use ${PROTOCOLS.join(', ')})`
    );
  }

  const pollMs = toNumber(env.GATEWAY_POLL_MS, properties.pollMs ?? 1000, 'GATEWAY_POLL_MS');
  if (pollMs < 100) {
    throw new Error('GATEWAY_POLL_MS deve ser maior ou igual a 100');
  }

  let symbolsFile = env.GATEWAY_SYMBOLS_FILE
    ? path.resolve(env.GATEWAY_SYMBOLS_FILE)
    : properties.symbolsFile
      ? resolveProfilePath(properties.symbolsFile, propertiesFile)
      : null;
  const modbusFile = env.MODBUS_SYMBOLS_FILE
    ? path.resolve(env.MODBUS_SYMBOLS_FILE)
    : resolveProfilePath(
        properties.modbusSymbolsFile || path.basename(DEFAULT_MODBUS_FILE),
        propertiesFile
      );

  let symbolsConfig;
  if (protocol === 'modbus') {
    symbolsFile = modbusFile;
    symbolsConfig = readJson(modbusFile);
  } else if (symbolsFile) {
    symbolsConfig = readJson(symbolsFile);
  } else if (properties.symbols && typeof properties.symbols === 'object') {
    symbolsConfig = properties.symbols;
  } else {
    throw new Error(
      `Mapa de símbolos ausente em ${propertiesFile}; defina "symbols" ou GATEWAY_SYMBOLS_FILE.`
    );
  }

  return {
    propertiesFile,
    symbolsFile: protocol === 'modbus' ? modbusFile : symbolsFile,
    protocol,
    machineId: env.GATEWAY_MACHINE_ID || env.MACHINE_ID || properties.machineId || 'Linha-01',
    pollMs,
    backendUrl: env.BACKEND_URL || properties.backendUrl || 'http://localhost:3000',
    plcVersion: env.PLC_VERSION || properties.plcVersion || null,
    symbols: symbolsConfig.symbols ?? symbolsConfig,
    ads: {
      targetAmsNetId:
        env.ADS_TARGET_AMS_NET_ID || properties.ads?.targetAmsNetId || '39.73.228.205.1.1',
      routeIp: properties.ads?.routeIp || null,
      targetAdsPort: toNumber(
        env.ADS_TARGET_PORT,
        properties.ads?.targetAdsPort ?? 851,
        'ADS_TARGET_PORT'
      ),
      timeoutMs: toNumber(
        env.ADS_TIMEOUT_MS,
        properties.ads?.timeoutMs ?? 5000,
        'ADS_TIMEOUT_MS'
      ),
      // O gateway recria o cliente ADS a cada poll quando a leitura falha.
      // Duas reconexões automáticas (biblioteca + gateway) competem pela mesma
      // porta local do router e impedem a recuperação após queda do TwinCAT.
      autoReconnect: toBoolean(env.ADS_AUTO_RECONNECT, properties.ads?.autoReconnect ?? false),
    },
    opcua: {
      endpointUrl: env.OPCUA_ENDPOINT_URL || 'opc.tcp://localhost:4840',
      userName: env.OPCUA_USERNAME || null,
      password: env.OPCUA_PASSWORD || null,
      securityMode: env.OPCUA_SECURITY_MODE || 'None',
      securityPolicy: env.OPCUA_SECURITY_POLICY || 'None',
    },
    modbus: {
      host: env.MODBUS_HOST || '127.0.0.1',
      port: toNumber(env.MODBUS_PORT, 502, 'MODBUS_PORT'),
      unitId: toNumber(env.MODBUS_UNIT_ID, symbolsConfig.unitId ?? 1, 'MODBUS_UNIT_ID'),
    },
    simulator: {
      autoStart: toBoolean(env.SIMULATOR_AUTO_START, true),
    },
    control: {
      // Mesmo token definido no backend (SYSTEM_CONTROL_TOKEN).
      token: env.PI40_CONTROL_TOKEN || 'pi40-local-control',
      commandPath:
        env.PI40_CONTROL_COMMAND_PATH ||
        path.resolve(__dirname, '../../runtime/system-command.json'),
    },
  };
}

module.exports = {
  PROTOCOLS,
  DEFAULT_PROPERTIES_FILE,
  DEFAULT_MODBUS_FILE,
  loadConfig,
};
