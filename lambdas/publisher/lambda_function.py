"""Lambda 1: disparada pelo S3 (ObjectCreated) e publica no tópico SNS.

Variáveis de ambiente:
    SNS_TOPIC_ARN  ARN do tópico SNS que fará o fan-out para as filas SQS.
"""

import json
import os
import urllib.parse
from functools import cache

import boto3

from comum import log


@cache
def sns():
    return boto3.client("sns")


def lambda_handler(event, context):
    publicados = 0
    for record in event.get("Records", []):
        s3 = record["s3"]
        bucket = s3["bucket"]["name"]
        chave = urllib.parse.unquote_plus(s3["object"]["key"])
        extensao = chave.rsplit(".", 1)[-1].lower() if "." in chave else "sem_extensao"
        sequencer = s3["object"]["sequencer"]

        mensagem = {
            # Identifica o EVENTO do S3, não a entrega: o mesmo evento entregue duas vezes
            # tem o mesmo event_id, e os consumidores gravam por cima em vez de duplicar.
            "event_id": f"{bucket}/{chave}#{sequencer}",
            "bucket": bucket,
            "key": chave,
            "size": s3["object"].get("size", 0),
            "sequencer": sequencer,  # ordem dos eventos de uma mesma chave
            "event_name": record["eventName"],
            "event_time": record["eventTime"],
        }

        # Se falhar, a exceção sobe e o S3 tenta o evento de novo; mensagens já publicadas
        # saem repetidas, o que os consumidores (idempotentes) absorvem.
        sns().publish(
            TopicArn=os.environ["SNS_TOPIC_ARN"],
            Subject="Novo arquivo no S3",
            Message=json.dumps(mensagem),
            # Atributo para filtros de assinatura (desafio extra)
            MessageAttributes={"extensao": {"DataType": "String", "StringValue": extensao}},
        )
        publicados += 1
        log("info", "evento publicado", event_id=mensagem["event_id"], extensao=extensao)

    return {"publicados": publicados}
