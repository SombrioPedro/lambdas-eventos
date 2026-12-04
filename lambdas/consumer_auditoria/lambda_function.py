"""Lambda 3: consome a fila SQS B e grava o histórico de eventos no DynamoDB.

Variáveis de ambiente:
    TABLE_NAME  Tabela DynamoDB (chave de partição: "event_id" String,
                                 chave de classificação: "event_time" String).
"""

import os
from functools import cache

import boto3

from comum import processar_lote


@cache
def tabela():
    return boto3.resource("dynamodb").Table(os.environ["TABLE_NAME"])


def gravar(msg):
    # event_id vem do publisher e identifica o evento do S3 (não a entrega da fila):
    # uma entrega repetida grava o mesmo item por cima, sem duplicar o histórico.
    tabela().put_item(
        Item={
            "event_id": msg["event_id"],
            "event_time": msg["event_time"],
            "event_name": msg["event_name"],
            "bucket": msg["bucket"],
            "key": msg["key"],
        }
    )


def lambda_handler(event, context):
    return processar_lote(event, gravar)
