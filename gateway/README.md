# Gateway Industrial

Serviço que lê os sinais de um PLC/equipamento real, normaliza para o contrato de
telemetria da plataforma e publica em `POST /api/telemetry`.

Substitui o simulador na Fase 4, sem alterar backend nem dashboard.

## Protocolos

| Protocolo | Propriedade `protocol` | Dependência opcional |
| --- | --- | --- |
| TwinCAT ADS | `ads` | `ads-client` |
| OPC-UA | `opcua` | `node-opcua` |
| Modbus TCP | `modbus` | `modbus-serial` |
| Simulador local | `simulator` | — |

As dependências de protocolo são `optionalDependencies`. O perfil padrão é
`gateway/plc-properties.json`; o adaptador `simulator` pode ser selecionado por
variável de ambiente para testes sem hardware.

## Executar

```bash
cd gateway
npm install
INDUSTRIAL_PROTOCOL=simulator npm start
```

No PowerShell:

```powershell
cd gateway
npm install
$env:INDUSTRIAL_PROTOCOL='simulator'; npm start
```

Por padrão o gateway publica em `http://localhost:3000`. Rode o backend antes.

## Serviço Windows (integração real)

A integração com o TwinCAT depende do router ADS instalado no host, por isso o
gateway de produção roda como serviço Windows, e não no Docker Compose. O
wrapper WinSW fica em `gateway/service/`; o instalador valida o hash SHA-256 do
binário baixado e o arquivo `.exe` não é versionado.

Em um PowerShell **elevado (Administrador)**:

```powershell
cd gateway
npm install
.\scripts\install-service.ps1 -Action Install
.\scripts\install-service.ps1 -Action Status
```

Outras ações: `Start`, `Stop`, `Restart`, `Uninstall`. O serviço é
`PI40Gateway`, com início automático (atrasado), reinício em 10 s após falha e
logs rotacionados em `gateway/service/logs/`.

```powershell
Get-Content .\service\logs\PI40-Gateway.out.log -Tail 50
Get-Content .\service\logs\PI40-Gateway.err.log -Tail 50
```

A configuração da linha fica em `gateway/plc-properties.json`; ela é carregada
tanto pelo serviço quanto por `npm start`. Altere esse arquivo para trocar PLC,
AMS Net ID, IP de referência da rota, porta ADS ou mapa de símbolos. O IP é uma
referência para configurar/verificar a rota no TwinCAT Router do host; o cliente
ADS conecta pelo AMS Net ID. Variáveis de ambiente explícitas podem sobrescrever
o perfil. O serviço aponta para o arquivo em
`gateway/service/PI40-Gateway.xml`, então mudanças no perfil não exigem
reinstalação. O `<executable>` assume Node.js em `C:\Program Files\nodejs\node.exe`;
ajuste esse caminho no XML se a instalação for diferente.

Com o gateway ADS ativo, mantenha o serviço `simulator` do Compose parado para
não publicar telemetria sintética na mesma máquina.

## Configuração

O arquivo `plc-properties.json` concentra o protocolo, máquina, URL do backend,
intervalo de polling, mapa e propriedades de conexão ADS. `GATEWAY_PROPERTIES_FILE`
permite selecionar outro perfil; as variáveis de ambiente documentadas abaixo
continuam disponíveis como overrides.

### ADS

| Propriedade | Valor atual |
| --- | --- |
| `ads.targetAmsNetId` | `39.73.228.205.1.1` |
| `ads.routeIp` | `192.168.56.118` (referência da rota) |
| `ads.targetAdsPort` | `851` |
| `ads.timeoutMs` | `5000` |
| `ads.autoReconnect` | `false` |

O mapa `symbols` em `plc-properties.json` usa os símbolos `GVL_HMI.*` do
projeto original. O campo `step` é opcional: se o PLC expuser a etapa (recomendado,
ex.: `GVL_HMI.nStep`), adicione ao mapa; caso contrário o gateway a estima pelos
sinais de esteira, sensores e envase.

### Diagnóstico ADS (somente leitura)

Antes de publicar telemetria, valide a conexão e os símbolos sem escrever no CLP
nem chamar o backend:

```powershell
npm install
npm run diagnostico
```

O script `gateway/scripts/diagnostico-ads.js` conecta pelo router ADS local, lê o
perfil de `plc-properties.json`, lê o runtime (`readPlcRuntimeState`), carrega o
cache de símbolos/tipos e imprime o valor de cada símbolo do mapa configurado.
Use `--ams`, `--port`, `--timeout` ou `--symbols` para sobrescrever valores em
um diagnóstico pontual.

O AMS Net ID `39.73.228.205.1.1` é uma rota ADS estática configurada no host; ele
não deve ser usado como endereço IP. Em caso de
falha com `readTcSystemState(): Reading TwinCAT system state failed`, confira
no TwinCAT XAE se o PLC está conectado/ativado e se o runtime está em `Run` —
um PLC desconectado no XAE produz exatamente esse erro.

### OPC-UA

| Variável | Padrão |
| --- | --- |
| `OPCUA_ENDPOINT_URL` | `opc.tcp://localhost:4840` |
| `OPCUA_USERNAME` | — |
| `OPCUA_PASSWORD` | — |
| `OPCUA_SECURITY_MODE` | `None` |
| `OPCUA_SECURITY_POLICY` | `None` |

Para um mapa alternativo, `GATEWAY_SYMBOLS_FILE` pode apontar para um JSON com
NodeIds no lugar dos nomes ADS:

```json
{
  "symbols": {
    "running": "ns=4;s=MAIN.bRunning",
    "fillPercent": "ns=4;s=MAIN.nFillPercent",
    "filled": "ns=4;s=MAIN.nBottlesFilled",
    "capped": "ns=4;s=MAIN.nBottlesCapped",
    "total": "ns=4;s=MAIN.nProductionTotal"
  }
}
```

### Modbus TCP

| Variável | Padrão |
| --- | --- |
| `MODBUS_HOST` | `127.0.0.1` |
| `MODBUS_PORT` | `502` |
| `MODBUS_UNIT_ID` | `1` (ou `unitId` do arquivo) |

O mapa usa `type` (`coil`, `discrete`, `input`, `holding`), `address`, `words`
(1 ou 2), `signed`, `scale` e `offset`. Exemplo em `modbus.config.json`.

## Normalização

- Booleanos aceitam `true/false`, `0/1` e strings `true/on/yes/1`.
- `fillPercent` é arredondado e limitado a 0–100.
- Contadores são inteiros não negativos; `total` ausente vira
  `min(filled, capped)`.
- `bottlePositioned`, `evInterlock` e `atInterlock` são derivados dos sensores e
  da esteira quando o PLC não os expõe.
- Falhas de publicação em `5xx`/rede têm novas tentativas; erros `4xx` não.

## Testes

```bash
cd gateway
npm test
npm run check
```
