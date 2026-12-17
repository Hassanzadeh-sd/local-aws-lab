terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.95"
    }
  }
}

provider "aws" {
  region = "us-east-1"
  # NOTE: do NOT hard-code fake keys like access_key = "EMULATOR".
  # The emulator validates SigV4 signatures against the credentials it
  # generates in ~/.aws/emulator/9297/emulator_credentials, and rejects
  # anything else with 403 InvalidAccessKeyId. Credentials are picked up
  # from AWS_SHARED_CREDENTIALS_FILE set by scripts/env.sh.

  skip_credentials_validation = true
  skip_metadata_api_check     = true
  skip_region_validation      = true
  skip_requesting_account_id  = true

  endpoints {
    s3 = "https://127.0.0.1:9297"
  }

  s3_use_path_style = true
}

resource "aws_s3_bucket" "local" {
  bucket = "terraform-local-bucket"
}

output "bucket" {
  value = aws_s3_bucket.local.id
}
