#!/usr/bin/env bash
# Smoke test de ponta a ponta: envia um arquivo ao bucket e espera ele aparecer
# no catálogo e na auditoria. Uso: smoke.sh <bucket> <tabela_catalogo> <tabela_auditoria>
set -euo pipefail

bucket=$1 catalogo=$2 auditoria=$3
key="smoke/${GITHUB_RUN_ID:-local}-${GITHUB_RUN_ATTEMPT:-1}.txt"

echo "smoke ${GITHUB_SHA:-local}" | aws s3 cp - "s3://$bucket/$key"
echo "Enviado s3://$bucket/$key"

for i in $(seq 1 24); do
  no_catalogo=$(aws dynamodb get-item --table-name "$catalogo" \
    --key "{\"key\":{\"S\":\"$key\"}}" --query 'Item.key.S' --output text)
  na_auditoria=$(aws dynamodb query --table-name "$auditoria" --index-name por_arquivo \
    --key-condition-expression '#k = :k' --expression-attribute-names '{"#k":"key"}' \
    --expression-attribute-values "{\":k\":{\"S\":\"$key\"}}" --select COUNT --query Count --output text)
  echo "tentativa $i: catálogo=$no_catalogo auditoria=$na_auditoria"
  if [ "$no_catalogo" = "$key" ] && [ "$na_auditoria" -ge 1 ]; then
    aws s3 rm "s3://$bucket/$key" > /dev/null # o bucket não acumula lixo; as tabelas guardam o histórico
    echo "Fluxo OK: o arquivo chegou nas duas tabelas."
    exit 0
  fi
  sleep 5
done

echo "::error::Smoke test falhou: $key não chegou nas duas tabelas em 2 minutos. Veja os logs das Lambdas e as DLQs."
exit 1
