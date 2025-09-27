terraform {
  required_version = ">= 1.10.0"

  backend "s3" {
    bucket       = "k8s-terraform-state-3213213" # Replace with your bucket name
    key          = "k8s/terraform.tfstate"
    region       = "us-east-1"
    use_lockfile = true # ✅ enables native S3 locking (no DynamoDB needed)
    # dynamodb_table = "k8s-terraform-lock"
    encrypt = true
  }
}
