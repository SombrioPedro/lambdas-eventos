"""Lambda 2: consome a fila SQS A e grava o catálogo de arquivos no DynamoDB.

Variáveis de ambiente:
    TABLE_NAME  Tabela DynamoDB (chave de partição: "key", tipo String).
"""
import json
import os

import boto3

tabela = boto3.resource("dynamodb").Table(os.environ["TABLE_NAME"])


def extrair_mensagem(body):
    """Aceita tanto o envelope do SNS quanto 'raw message delivery'."""
    dados = json.loads(body)
    if isinstance(dados, dict) and "Message" in dados and "TopicArn" in dados:
        return json.loads(dados["Message"])
    return dados


def lambda_handler(event, context):
    falhas = []
    for record in event["Records"]:
        try:
            msg = extrair_mensagem(record["body"])
            tabela.put_item(
                Item={
                    "key": msg["key"],
                    "bucket": msg["bucket"],
                    "size": int(msg["size"]),
                    "ultima_modificacao": msg["event_time"],
                }
            )
        except Exception as erro:  # noqa: BLE001
            print(f"Erro na mensagem {record['messageId']}: {erro}")
            falhas.append({"itemIdentifier": record["messageId"]})

    # Requer "Report batch item failures" habilitado no event source mapping
    return {"batchItemFailures": falhas}
