"""Lambda 1: disparada pelo S3 (ObjectCreated) e publica no tópico SNS.

Variáveis de ambiente:
    SNS_TOPIC_ARN  ARN do tópico SNS que fará o fan-out para as filas SQS.
"""
import json
import os
import urllib.parse

import boto3

sns = boto3.client("sns")
TOPIC_ARN = os.environ["SNS_TOPIC_ARN"]


def lambda_handler(event, context):
    publicados = 0
    for record in event.get("Records", []):
        s3 = record["s3"]
        chave = urllib.parse.unquote_plus(s3["object"]["key"])
        extensao = chave.rsplit(".", 1)[-1].lower() if "." in chave else "sem_extensao"

        mensagem = {
            "bucket": s3["bucket"]["name"],
            "key": chave,
            "size": s3["object"].get("size", 0),
            "event_name": record["eventName"],
            "event_time": record["eventTime"],
        }

        sns.publish(
            TopicArn=TOPIC_ARN,
            Subject="Novo arquivo no S3",
            Message=json.dumps(mensagem),
            # Atributo útil para filtros de assinatura (desafio extra)
            MessageAttributes={
                "extensao": {"DataType": "String", "StringValue": extensao}
            },
        )
        publicados += 1

    print(f"Mensagens publicadas: {publicados}")
    return {"publicados": publicados}
