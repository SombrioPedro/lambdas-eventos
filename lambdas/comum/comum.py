"""Código compartilhado pelas 3 Lambdas (empacotado junto com cada uma)."""

import json


def log(nivel, msg, **campos):
    """Log em JSON, uma linha por evento: o CloudWatch/Loki consultam por campo."""
    print(json.dumps({"level": nivel, "msg": msg, **campos}, default=str, ensure_ascii=False))


def extrair_mensagem(body):
    """Aceita tanto o envelope do SNS quanto 'raw message delivery'."""
    dados = json.loads(body)
    if isinstance(dados, dict) and "Message" in dados and "TopicArn" in dados:
        return json.loads(dados["Message"])
    return dados


def sequencer_ordenavel(sequencer):
    """O `sequencer` do S3 ordena os eventos de uma mesma chave, mas tem tamanho variável.

    A AWS manda comparar completando o menor com zeros à direita; com tamanho fixo,
    a comparação de texto (inclusive a do DynamoDB) passa a respeitar essa ordem.
    """
    return sequencer.upper().ljust(64, "0")


def processar_lote(event, processar):
    """Processa cada mensagem SQS; só as que falharem voltam para a fila.

    Requer "Report batch item failures" no event source mapping. Uma mensagem que
    falha sempre (ex.: JSON inválido) vai para a DLQ depois de `maxReceiveCount`.
    """
    falhas = []
    for record in event["Records"]:
        try:
            processar(extrair_mensagem(record["body"]))
        except Exception as erro:  # noqa: BLE001 - qualquer falha volta para a fila
            log(
                "error",
                "falha ao processar mensagem",
                message_id=record["messageId"],
                erro=str(erro),
            )
            falhas.append({"itemIdentifier": record["messageId"]})
    return {"batchItemFailures": falhas}
