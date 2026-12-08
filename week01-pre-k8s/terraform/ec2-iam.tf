data "aws_iam_policy_document" "trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ec2" {
  name               = "music-ec2-role"
  assume_role_policy = data.aws_iam_policy_document.trust.json
}

data "aws_iam_policy_document" "permission" {
  statement {
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }
  statement {
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:GetDownloadUrlForLayer",
      "ecr:BatchGetImage"
    ]
    resources = [
      for r in aws_ecr_repository.this : r.arn
    ]
  }
  statement {
    actions = [
      "s3:PutObject"
    ]
    resources = ["${aws_s3_bucket.music_backup_bucket.arn}/postgres/*"]
  }
  statement {
    actions = [
      "s3:ListBucket"
    ]
    resources = [aws_s3_bucket.music_backup_bucket.arn]
  }
  statement {
    actions   = ["s3:ListBucket", "s3:GetBucketLocation"]
    resources = ["${aws_s3_bucket.k8s_backup.arn}"]
  }
  statement {
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:AbortMultipartUpload", "s3:ListMultipartUploadParts"]
    resources = ["${aws_s3_bucket.k8s_backup.arn}/*"]
  }
}
resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.ec2.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy" "ec2" {
  name   = "pull_ecr"
  role   = aws_iam_role.ec2.name
  policy = data.aws_iam_policy_document.permission.json
}

resource "aws_iam_instance_profile" "ec2" {
  name = "music-ec2"
  role = aws_iam_role.ec2.name
}
