"""Lambda 2: consome a fila SQS A e grava o catálogo de arquivos no DynamoDB.

Variáveis de ambiente:
    TABLE_NAME  Tabela DynamoDB (chave de partição: "key", tipo String).
"""

import os
from functools import cache

import boto3
from botocore.exceptions import ClientError

from comum import log, processar_lote, sequencer_ordenavel


@cache
def tabela():
    return boto3.resource("dynamodb").Table(os.environ["TABLE_NAME"])


def gravar(msg):
    sequencer = sequencer_ordenavel(msg["sequencer"])
    try:
        tabela().put_item(
            Item={
                "key": msg["key"],
                "bucket": msg["bucket"],
                "size": int(msg["size"]),
                "ultima_modificacao": msg["event_time"],
                "sequencer": sequencer,
            },
            # As filas não garantem ordem: só grava se for o evento mais novo daquela chave.
            ConditionExpression="attribute_not_exists(#k) OR #s < :s",
            ExpressionAttributeNames={"#k": "key", "#s": "sequencer"},
            ExpressionAttributeValues={":s": sequencer},
        )
    except ClientError as erro:
        if erro.response["Error"]["Code"] != "ConditionalCheckFailedException":
            raise
        # Evento antigo ou repetido: o catálogo já tem algo igual ou mais novo. Não é erro.
        log(
            "info", "evento ignorado (antigo ou repetido)", key=msg["key"], event_id=msg["event_id"]
        )


def lambda_handler(event, context):
    return processar_lote(event, gravar)
