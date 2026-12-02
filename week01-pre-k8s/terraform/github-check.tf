# SSM document chỉ làm một việc: so tag trong Git với image đang chạy.
# Role không có approval nên KHÔNG được dùng AWS-RunShellScript (chạy lệnh tùy ý),
# chỉ được SendCommand với document này. Tham số bị khoá bằng allowedPattern.
resource "aws_ssm_document" "drift_check" {
  name            = "music-drift-check"
  document_type   = "Command"
  document_format = "JSON"

  content = jsonencode({
    schemaVersion = "2.2"
    description   = "Compare image tags in Git (image.env, base64) with running containers"
    parameters = {
      desired = {
        type           = "String"
        description    = "Base64 of deploy/image.env"
        allowedPattern = "^[A-Za-z0-9+/=]{1,1000}$"
      }
    }
    mainSteps = [{
      action = "aws:runShellScript"
      name   = "check"
      inputs = {
        runCommand = [
          "set -e",
          "printf %s {{desired}} | base64 -d | sudo -u ubuntu tee /home/ubuntu/image.env.check >/dev/null",
          "sudo -u ubuntu -H /home/ubuntu/music/scripts/deploy.sh --check /home/ubuntu/image.env.check",
        ]
      }
    }]
  })
}

data "aws_iam_policy_document" "github_check_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = var.github_check_subjects
    }
  }
}

resource "aws_iam_role" "github_check" {
  name               = "github-actions-drift"
  assume_role_policy = data.aws_iam_policy_document.github_check_trust.json
}

data "aws_iam_policy_document" "github_check" {
  statement {
    actions = ["ssm:SendCommand"]
    resources = [
      "arn:aws:ec2:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:instance/${module.ec2_instance.id}",
      aws_ssm_document.drift_check.arn,
    ]
  }
  statement {
    actions   = ["ssm:GetCommandInvocation"]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "github_check" {
  name   = "ssm_drift_check"
  role   = aws_iam_role.github_check.name
  policy = data.aws_iam_policy_document.github_check.json
}

output "github_check_role_arn" {
  description = "ARN role kiểm drift cho GitHub Actions"
  value       = aws_iam_role.github_check.arn
}
