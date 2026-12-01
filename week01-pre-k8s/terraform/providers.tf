terraform {
  required_version = ">= 1.5"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
  backend "s3" {
    bucket       = "music-tfstate-879601755746"
    key          = "week01/terraform.tfstate"
    region       = "ap-southeast-1"
    encrypt      = true
    use_lockfile = true
  }

}

# Không khai báo access key: provider tự dùng IAM role gắn vào instance (devbox-role).
provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project   = "devops-internship"
      ManagedBy = "terraform"
    }
  }
}
