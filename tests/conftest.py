"""Monta na memória (moto) o mesmo desenho da AWS: SNS -> 2 filas SQS e 2 tabelas."""

import importlib.util
import json
import os
import sys
from pathlib import Path

import boto3
import pytest
from moto import mock_aws

RAIZ = Path(__file__).resolve().parent.parent / "lambdas"
sys.path.insert(0, str(RAIZ / "comum"))  # na Lambda, comum.py fica na raiz do pacote

os.environ.update(
    AWS_DEFAULT_REGION="us-east-1",
    AWS_ACCESS_KEY_ID="testing",
    AWS_SECRET_ACCESS_KEY="testing",
)


def carregar(nome):
    """As 3 Lambdas se chamam lambda_function.py; carrega cada uma com um nome próprio."""
    spec = importlib.util.spec_from_file_location(nome, RAIZ / nome / "lambda_function.py")
    modulo = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(modulo)
    return modulo


@pytest.fixture
def aws(monkeypatch):
    with mock_aws():
        sns = boto3.client("sns")
        sqs = boto3.client("sqs")
        ddb = boto3.client("dynamodb")

        topico = sns.create_topic(Name="eventos")["TopicArn"]
        filas = {}
        for nome in ("arquivos", "auditoria"):
            url = sqs.create_queue(QueueName=nome)["QueueUrl"]
            arn = sqs.get_queue_attributes(QueueUrl=url, AttributeNames=["QueueArn"])["Attributes"][
                "QueueArn"
            ]
            sns.subscribe(TopicArn=topico, Protocol="sqs", Endpoint=arn)
            filas[nome] = url

        ddb.create_table(
            TableName="catalogo",
            KeySchema=[{"AttributeName": "key", "KeyType": "HASH"}],
            AttributeDefinitions=[{"AttributeName": "key", "AttributeType": "S"}],
            BillingMode="PAY_PER_REQUEST",
        )
        ddb.create_table(
            TableName="auditoria",
            KeySchema=[
                {"AttributeName": "event_id", "KeyType": "HASH"},
                {"AttributeName": "event_time", "KeyType": "RANGE"},
            ],
            AttributeDefinitions=[
                {"AttributeName": "event_id", "AttributeType": "S"},
                {"AttributeName": "event_time", "AttributeType": "S"},
            ],
            BillingMode="PAY_PER_REQUEST",
        )
        monkeypatch.setenv("SNS_TOPIC_ARN", topico)
        yield {"sqs": sqs, "filas": filas, "ddb": boto3.resource("dynamodb")}


def evento_s3(chave="relatorio+final.PDF", tamanho=10, sequencer="0055AED6DCD90281E5"):
    return {
        "Records": [
            {
                "eventName": "ObjectCreated:Put",
                "eventTime": "2026-12-04T22:00:00.000Z",
                "s3": {
                    "bucket": {"name": "bucket-teste"},
                    "object": {"key": chave, "size": tamanho, "sequencer": sequencer},
                },
            }
        ]
    }


def ler_fila(aws, nome):
    """Lê as mensagens como o event source mapping entregaria para a Lambda."""
    resp = aws["sqs"].receive_message(QueueUrl=aws["filas"][nome], MaxNumberOfMessages=10)
    return {
        "Records": [
            {"messageId": m["MessageId"], "body": m["Body"]} for m in resp.get("Messages", [])
        ]
    }


def corpo_sqs(msg):
    """Envelope que o SNS coloca na fila (assinatura sem raw delivery)."""
    return json.dumps({"TopicArn": "arn:aws:sns:us-east-1:123:eventos", "Message": json.dumps(msg)})
