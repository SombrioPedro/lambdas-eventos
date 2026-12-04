import json

from comum import sequencer_ordenavel
from conftest import carregar, corpo_sqs, evento_s3, ler_fila


def test_fluxo_completo_s3_ate_as_duas_tabelas(aws, monkeypatch):
    publisher = carregar("publisher")
    assert publisher.lambda_handler(evento_s3(), None) == {"publicados": 1}

    # O SNS fez o fan-out: a mesma mensagem chegou nas duas filas.
    lote_a, lote_b = ler_fila(aws, "arquivos"), ler_fila(aws, "auditoria")
    assert len(lote_a["Records"]) == len(lote_b["Records"]) == 1

    monkeypatch.setenv("TABLE_NAME", "catalogo")
    assert carregar("consumer_arquivos").lambda_handler(lote_a, None) == {"batchItemFailures": []}
    monkeypatch.setenv("TABLE_NAME", "auditoria")
    assert carregar("consumer_auditoria").lambda_handler(lote_b, None) == {"batchItemFailures": []}

    item = aws["ddb"].Table("catalogo").get_item(Key={"key": "relatorio final.PDF"})["Item"]
    assert item["size"] == 10  # "+" na chave do S3 virou espaço
    historico = aws["ddb"].Table("auditoria").scan()["Items"]
    assert [h["event_id"] for h in historico] == [
        "bucket-teste/relatorio final.PDF#0055AED6DCD90281E5"
    ]


def test_atributo_extensao_para_filtro_do_sns(aws, monkeypatch):
    publisher = carregar("publisher")
    chamadas = []
    monkeypatch.setattr(publisher.sns(), "publish", lambda **kw: chamadas.append(kw))
    publisher.lambda_handler(evento_s3(chave="pasta/sem-extensao"), None)
    publisher.lambda_handler(evento_s3(chave="a.TAR.GZ"), None)
    extensoes = [c["MessageAttributes"]["extensao"]["StringValue"] for c in chamadas]
    assert extensoes == ["sem_extensao", "gz"]


def mensagem(sequencer, tamanho):
    return {
        "event_id": f"bucket-teste/a.txt#{sequencer}",
        "bucket": "bucket-teste",
        "key": "a.txt",
        "size": tamanho,
        "sequencer": sequencer,
        "event_name": "ObjectCreated:Put",
        "event_time": "2026-12-04T22:00:00.000Z",
    }


def lote(*msgs):
    return {"Records": [{"messageId": f"m{i}", "body": corpo_sqs(m)} for i, m in enumerate(msgs)]}


def test_catalogo_ignora_evento_mais_antigo_que_chega_atrasado(aws, monkeypatch):
    monkeypatch.setenv("TABLE_NAME", "catalogo")
    consumer = carregar("consumer_arquivos")
    novo, antigo = mensagem("0055AED6DCD90281E6", 200), mensagem("0055AED6DCD90281E5", 100)

    assert consumer.lambda_handler(lote(novo, antigo), None) == {"batchItemFailures": []}
    assert aws["ddb"].Table("catalogo").get_item(Key={"key": "a.txt"})["Item"]["size"] == 200


def test_auditoria_nao_duplica_entrega_repetida(aws, monkeypatch):
    monkeypatch.setenv("TABLE_NAME", "auditoria")
    consumer = carregar("consumer_auditoria")
    msg = mensagem("0055AED6DCD90281E5", 100)

    # Mesma mensagem entregue duas vezes, com messageIds diferentes (como faz o SNS).
    consumer.lambda_handler(lote(msg, msg), None)
    assert len(aws["ddb"].Table("auditoria").scan()["Items"]) == 1


def test_mensagem_invalida_volta_para_a_fila_e_as_validas_seguem(aws, monkeypatch):
    monkeypatch.setenv("TABLE_NAME", "auditoria")
    consumer = carregar("consumer_auditoria")
    evento = lote(mensagem("0055AED6DCD90281E5", 1))
    evento["Records"].append({"messageId": "quebrada", "body": "{ nao e json"})

    assert consumer.lambda_handler(evento, None) == {
        "batchItemFailures": [{"itemIdentifier": "quebrada"}]
    }
    assert len(aws["ddb"].Table("auditoria").scan()["Items"]) == 1


def test_sequencer_de_tamanhos_diferentes_compara_na_ordem_certa():
    # Regra da AWS: completa o menor com zeros à direita antes de comparar.
    assert sequencer_ordenavel("0055AED6DCD90281E5") < sequencer_ordenavel("0055AED6DCD90281E50001")
    assert sequencer_ordenavel("0055AED6DCD90281E5") < sequencer_ordenavel("0055AED6DCD90281E6")
    assert json.dumps(sequencer_ordenavel("ab")).startswith('"AB000')
