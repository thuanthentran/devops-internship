resource "aws_dlm_lifecycle_policy" "ebs_daily" {
  description        = "Daily EBS snapshot of RKE2 nodes"
  execution_role_arn = aws_iam_role.dlm.arn
  state              = "ENABLED"

  policy_details {
    # INSTANCE: chup moi o gan vao instance co tag khop, cung mot thoi diem.
    resource_types = ["INSTANCE"]

    target_tags = {
      Backup = "daily"
    }

    schedule {
      name      = "daily"
      copy_tags = true

      create_rule {
        interval      = 24
        interval_unit = "HOURS"
        times         = ["03:00"] # UTC, tuc 10:00 gio VN
      }

      retain_rule {
        count = 3
      }

      tags_to_add = {
        SnapshotCreator = "dlm"
      }
    }
  }
}
