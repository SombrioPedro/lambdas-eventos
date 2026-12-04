# Lambdas orientadas a eventos: S3 → SNS → SQS → DynamoDB

```
Upload no S3 ──► publisher ──► SNS (fan-out) ──┬─► SQS A ──► consumer_arquivos  ──► DynamoDB: catálogo
                                               └─► SQS B ──► consumer_auditoria ──► DynamoDB: histórico
```

| Lambda               | Entrada              | Saída                                              |
| -------------------- | -------------------- | -------------------------------------------------- |
| `publisher`          | evento `ObjectCreated` do S3 | mensagem no SNS com o atributo `extensao`  |
| `consumer_arquivos`  | fila A               | estado atual de cada arquivo (chave `key`)         |
| `consumer_auditoria` | fila B               | um item por evento (`event_id` + `event_time`)     |

## Correções feitas no código original

O código como foi recebido está no primeiro commit do repositório (`git log`).

| Problema                                                                                                      | Correção                                                                                                            |
| ------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------- |
| Auditoria usava o `messageId` da **fila** como ID: uma entrega repetida do SNS virava um evento duplicado     | `event_id` derivado do **evento do S3** (`bucket/chave#sequencer`), criado no publisher                              |
| Catálogo gravava na ordem de chegada: um evento antigo atrasado sobrescrevia o estado novo                    | Gravação condicional pelo `sequencer` do S3: só grava se for mais novo                                               |
| `extrair_mensagem` copiada nas duas Lambdas                                                                   | Código comum em `lambdas/comum/comum.py`, empacotado junto com cada Lambda                                           |
| Logs em texto livre (`print`)                                                                                 | Logs em JSON, consultáveis por campo                                                                                 |
| Sem testes                                                                                                    | `pytest` + `moto`: fluxo completo, entrega duplicada, evento fora de ordem e mensagem inválida                       |

Comportamentos do original que foram **mantidos**: falha parcial de lote (`batchItemFailures`),
os dois formatos de mensagem do SNS (envelope ou _raw delivery_), o atributo `extensao` e o
formato das duas tabelas.

## Rodando os testes

```bash
python -m venv .venv
.venv/Scripts/python -m pip install -r requirements-dev.txt   # Linux/macOS: .venv/bin/...
.venv/Scripts/python -m pytest
.venv/Scripts/ruff check . && .venv/Scripts/ruff format --check .
```

Os testes não acessam a AWS: o `moto` simula S3, SNS, SQS e DynamoDB na memória.
