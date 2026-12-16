###############################################################################
## The state of the roots
###############################################################################

## The bucket for the state of the roots, one object per root
resource "aws_s3_bucket" "tofu_state" {
  bucket = "lares-tofu-state"

  lifecycle {
    prevent_destroy = true
  }
}

## A state overwritten by mistake comes back from its previous version
resource "aws_s3_bucket_versioning" "tofu_state" {
  bucket = aws_s3_bucket.tofu_state.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_public_access_block" "tofu_state" {
  bucket = aws_s3_bucket.tofu_state.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

## S3 encrypts what it stores; the state arrives encrypted already (state.tf)
resource "aws_s3_bucket_server_side_encryption_configuration" "tofu_state" {
  bucket = aws_s3_bucket.tofu_state.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

## Every write and every lock leaves a version behind; versions go after 90 days, a lock's delete marker with its last version
resource "aws_s3_bucket_lifecycle_configuration" "tofu_state" {
  bucket = aws_s3_bucket.tofu_state.id

  rule {
    id     = "expire-old-versions"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 90
    }

    expiration {
      expired_object_delete_marker = true
    }
  }

  depends_on = [aws_s3_bucket_versioning.tofu_state]
}

## The key a root encrypts its state and plan with (state.tf); AWS rotates it once a year
resource "aws_kms_key" "tofu_state" {
  description         = "Encrypts the OpenTofu state and plan of the roots"
  enable_key_rotation = true

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_kms_alias" "tofu_state" {
  name          = "alias/lares-tofu-state"
  target_key_id = aws_kms_key.tofu_state.key_id
}
