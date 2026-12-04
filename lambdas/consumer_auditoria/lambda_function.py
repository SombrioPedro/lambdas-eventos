"""Lambda 3: consome a fila SQS B e grava o histórico de eventos no DynamoDB.

Variáveis de ambiente:
    TABLE_NAME  Tabela DynamoDB (chave de partição: "event_id" String,
                                 chave de classificação: "event_time" String).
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
                    "event_id": record["messageId"],
                    "event_time": msg["event_time"],
                    "event_name": msg["event_name"],
                    "bucket": msg["bucket"],
                    "key": msg["key"],
                }
            )
        except Exception as erro:  # noqa: BLE001
            print(f"Erro na mensagem {record['messageId']}: {erro}")
            falhas.append({"itemIdentifier": record["messageId"]})

    return {"batchItemFailures": falhas}
