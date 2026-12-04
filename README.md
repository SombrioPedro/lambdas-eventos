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

## Infraestrutura (Terraform)

```
infra/
├── bootstrap/        roda 1x, à mão: bucket do state + papel OIDC da pipeline
├── modules/fluxo/    o fluxo inteiro: bucket, SNS, filas + DLQs, Lambdas, tabelas, alarmes
└── envs/
    ├── homolog/      module "fluxo" com env = "homolog"
    └── prod/         module "fluxo" com env = "prod" (proteção contra exclusão nas tabelas)
```

- Tudo tem o prefixo `pedros-eventos-*`: a conta AWS é compartilhada com a turma, e as
  permissões da pipeline só alcançam recursos com esse prefixo.
- Cada fila tem uma **DLQ** (a mensagem vai para lá depois de 3 falhas) e o publisher tem uma
  **fila de falhas** (evento do S3 que falhou 3 vezes não some).
- **9 alarmes** no CloudWatch: mensagem em qualquer DLQ, fila atrasada (mensagem mais velha que
  5 min) e erro em qualquer Lambda.

## Pipeline

| Evento                | O que roda                                                     |
| --------------------- | -------------------------------------------------------------- |
| Pull request          | CI: ruff + pytest, `terraform validate`, Trivy, actionlint     |
| Merge na `main`       | Deploy em **homolog** (automático)                             |
| Tag `v*`              | Deploy em **prod**, depois de aprovação no environment `prod`  |

A `main` é protegida: só recebe merge por PR, com os 4 checks da CI verdes.

Cada deploy entra na AWS por **OIDC** (sem chave guardada no GitHub), aplica o plano do
Terraform e roda o **smoke test** (`scripts/smoke.sh`): envia um arquivo de verdade ao bucket e
espera ele aparecer no catálogo e na auditoria. Se não aparecer em 2 minutos, o deploy falha.

### Subir uma versão para produção

```bash
git switch main && git pull
git tag -a v1.1.0 -m "o que mudou"
git push origin v1.1.0
```

Depois: **Actions → Deploy → Review deployments → `prod` → Approve and deploy**.

### Testar o fluxo à mão

```bash
BUCKET=$(aws s3 ls | grep -o 'pedros-eventos-homolog-uploads-[a-z0-9]*')
echo teste | aws s3 cp - "s3://$BUCKET/manual/teste.txt"
aws dynamodb get-item --table-name pedros-eventos-homolog-catalogo --key '{"key":{"S":"manual/teste.txt"}}'
aws dynamodb query --table-name pedros-eventos-homolog-auditoria --index-name por_arquivo \
  --key-condition-expression '#k = :k' --expression-attribute-names '{"#k":"key"}' \
  --expression-attribute-values '{":k":{"S":"manual/teste.txt"}}'
```
