resource "aws_s3_bucket" "k8s_backup" {
  bucket = var.k8s_backup_bucket
  tags = {
    Name        = "k8s cluster backup bucket"
    Environment = "prod"
  }
}



resource "aws_s3_bucket_public_access_block" "k8s_backup_access_block" {
  bucket = aws_s3_bucket.k8s_backup.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true

}

resource "aws_s3_bucket_server_side_encryption_configuration" "k8s_backup_encryption" {
  bucket = aws_s3_bucket.k8s_backup.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_versioning" "k8s_backup_versioning" {
  bucket = aws_s3_bucket.k8s_backup.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "k8s_lifecycle" {
  bucket = aws_s3_bucket.k8s_backup.id

  rule {
    id = "rule-2"
    filter {
    }
    noncurrent_version_expiration {
      noncurrent_days = 5
    }
    status = "Enabled"
  }

  depends_on = [aws_s3_bucket_versioning.k8s_backup_versioning]
}


data "aws_iam_policy_document" "k8s_backup" {
  statement {
    effect = "Deny"
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    actions = ["s3:*"]
    resources = [
      aws_s3_bucket.k8s_backup.arn,
      "${aws_s3_bucket.k8s_backup.arn}/*"
    ]
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "k8s-backup-policy" {
  bucket = aws_s3_bucket.k8s_backup.id

  policy     = data.aws_iam_policy_document.k8s_backup.json
  depends_on = [aws_s3_bucket_public_access_block.k8s_backup_access_block]
}
