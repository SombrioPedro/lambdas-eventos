# Usados pelo smoke test da pipeline.
output "bucket_uploads" {
  value = aws_s3_bucket.uploads.bucket
}

output "tabela_catalogo" {
  value = aws_dynamodb_table.catalogo.name
}

output "tabela_auditoria" {
  value = aws_dynamodb_table.auditoria.name
}
