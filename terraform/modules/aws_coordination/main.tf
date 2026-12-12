# Módulo aws_coordination (plan A): bucket S3 privado de coordinación del Portal U3.
# Guarda el bloqueo del ensayo (active.json), solicitudes de detención, fin de carga,
# eventos UTC y el token del operador (operator.json, cargado FUERA del pipeline).
# Es independiente del bucket del state de Terraform.
#
# force_destroy = true: el cierre del laboratorio (Fase 11) exporta antes los eventos
# del prefijo control/events/ (sin operator.json) y luego destruye por pipeline; sin
# esta opción el destroy fallaría por los objetos y versiones que deja el Portal.

resource "random_id" "suffix" {
  byte_length = 3
}

resource "aws_s3_bucket" "coord" {
  bucket        = "${var.name_prefix}-coord-${random_id.suffix.hex}"
  force_destroy = true

  tags = {
    Name = "${var.name_prefix}-coord"
    uso  = "coordinacion-portal"
  }
}

resource "aws_s3_bucket_ownership_controls" "coord" {
  bucket = aws_s3_bucket.coord.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "coord" {
  bucket = aws_s3_bucket.coord.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "coord" {
  bucket = aws_s3_bucket.coord.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_versioning" "coord" {
  bucket = aws_s3_bucket.coord.id

  versioning_configuration {
    status = "Enabled"
  }
}

# Ciclo de vida: el Portal reescribe active.json, stop/ y done/; las versiones antiguas
# expiran a los 30 días y las cargas incompletas a los 7 (control CKV2_AWS_61).
resource "aws_s3_bucket_lifecycle_configuration" "coord" {
  bucket = aws_s3_bucket.coord.id

  rule {
    id     = "expirar-versiones-antiguas"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 30
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  depends_on = [aws_s3_bucket_versioning.coord]
}
