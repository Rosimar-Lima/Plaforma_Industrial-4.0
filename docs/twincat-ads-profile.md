# Perfil de conexão PLC TwinCAT/ADS

O gateway carrega as propriedades da linha em
[`gateway/plc-properties.json`](../gateway/plc-properties.json). O serviço
Windows e a execução manual usam o mesmo perfil; a variável
`GATEWAY_PROPERTIES_FILE` seleciona outro arquivo, se necessário.

## Perfil atual

| Propriedade | Valor atual | Uso |
| --- | --- | --- |
| `protocol` | `ads` | Seleciona o adaptador TwinCAT ADS. |
| `machineId` | `Linha-01` | Código da máquina na API. |
| `backendUrl` | `http://localhost:3000` | Destino HTTP do gateway. |
| `pollMs` | `1000` | Intervalo entre leituras. |
| `ads.targetAmsNetId` | `39.73.228.205.1.1` | Identidade do alvo usada pelo cliente ADS. |
| `ads.routeIp` | `192.168.56.118` | Referência do IP associada à rota ADS no host. |
| `ads.targetAdsPort` | `851` | Runtime PLC TwinCAT. |
| `ads.timeoutMs` | `5000` | Timeout do cliente ADS. |
| `ads.autoReconnect` | `false` | A reconexão é controlada pelo gateway. |
| `symbols` | Objeto no perfil | Mapa dos símbolos `GVL_HMI.*`. |

O cliente ADS conecta pelo AMS Net ID; `ads.routeIp` é uma referência
operacional, **não** um endereço IP passado ao cliente. A associação Net ID →
IP deve existir no TwinCAT ADS Router do host. A leitura ADS do perfil atual foi
validada, mas o teste TCP direto ao IP informado na porta `48898` não respondeu;
confirme o IP efetivamente registrado no Router antes de reutilizar esse campo
em outra instalação.

## Ao apontar para outro PLC TwinCAT

1. Obtenha o AMS Net ID e o IP do novo alvo.
2. No TwinCAT ADS Router do host onde roda o gateway, crie/valide a rota entre o
   AMS Net ID novo e o IP do PLC. O IP não substitui o AMS Net ID no perfil.
3. Atualize `ads.targetAmsNetId` e `ads.routeIp` em
   `gateway/plc-properties.json`. Altere `ads.targetAdsPort` se o PLC usar outro
   runtime; `851` é o valor atual.
4. Mantenha o objeto `symbols` no perfil se o PLC expuser os mesmos símbolos e
   tipos `GVL_HMI.*`. Caso contrário, atualize esse objeto. Para um mapa
   alternativo, use `GATEWAY_SYMBOLS_FILE`.
5. Altere `machineId` somente se a nova linha precisar de um código diferente na
   API. `backendUrl`, `pollMs` e `ads.timeoutMs` também só mudam se o ambiente
   exigir.
6. Rode `npm run diagnostico` na pasta `gateway` para validar runtime e
   símbolos. Depois reinicie o gateway. Mantenha o serviço `simulator` parado.

Com o mesmo contrato de telemetria, o backend, o banco e o dashboard não precisam
de alterações. A integração ADS permanece somente leitura; comandos operacionais
continuam na IHM/PLC.

Variáveis de ambiente explícitas podem sobrescrever o perfil. Para evitar um
alvo diferente do arquivo, confira `gateway/.env` e o ambiente do processo se
o diagnóstico não usar o AMS Net ID esperado.
