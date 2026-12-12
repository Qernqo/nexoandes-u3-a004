output "bucket" {
  description = "Nombre del bucket de coordinación."
  value       = aws_s3_bucket.coord.bucket

  # El Portal exige bucket privado y cifrado antes de lanzar instancias.
  depends_on = [
    aws_s3_bucket_public_access_block.coord,
    aws_s3_bucket_server_side_encryption_configuration.coord,
    aws_s3_bucket_ownership_controls.coord,
  ]
}

output "arn" {
  description = "ARN del bucket de coordinación."
  value       = aws_s3_bucket.coord.arn
}

output "prefix" {
  description = "Prefijo de control común a todos los backends del Portal."
  value       = "${var.name_prefix}/control"
}
