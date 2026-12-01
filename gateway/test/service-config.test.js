'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const serviceDir = path.resolve(__dirname, '../service');
const configPath = path.join(serviceDir, 'PI40-Gateway.xml');
const installerPath = path.resolve(__dirname, '../scripts/install-service.ps1');

function read(file) {
  return fs.readFileSync(file, 'utf8');
}

test('configuração do WinSW aponta para o entrypoint do gateway', () => {
  const xml = read(configPath);

  assert.match(xml, /<id>PI40Gateway<\/id>/);
  assert.match(xml, /<executable>[^<]*node\.exe<\/executable>/i);
  assert.match(xml, /<arguments>[^<]*src[\\/]index\.js[^<]*<\/arguments>/);
  assert.match(xml, /<workingdirectory>[^<]*%BASE%[\\/]*\.\.[^<]*<\/workingdirectory>/);
});

test('serviço inicia com o Windows e reinicia após falha', () => {
  const xml = read(configPath);

  assert.match(xml, /<startmode>Automatic<\/startmode>/);
  assert.match(xml, /<delayedAutoStart\s*\/>/);
  assert.match(xml, /<onfailure action="restart" delay="10 sec"\/>/);
  assert.match(xml, /<logpath>[^<]*logs<\/logpath>/);
  assert.match(xml, /<log mode="roll-by-size">/);
});

test('serviço carrega o perfil central de propriedades do PLC', () => {
  const xml = read(configPath);
  assert.ok(
    xml.includes('<env name="GATEWAY_PROPERTIES_FILE" value="%BASE%\\..\\plc-properties.json"/>')
  );
  assert.doesNotMatch(xml, /<env name="ADS_TARGET_AMS_NET_ID"/);
});

test('instalador exige administrador e fixa o hash do WinSW', () => {
  const installer = read(installerPath);

  assert.match(installer, /WindowsPrincipal/);
  assert.match(installer, /WindowsBuiltInRole/);
  assert.match(installer, /WinSW\.NET462\.exe_Release/);
  assert.match(installer, /WinSwSha256 = '[0-9a-f]{64}'/);
});
