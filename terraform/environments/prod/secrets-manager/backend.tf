terraform {

  backend "s3" {

    bucket         = "vauras-terraform-state"
    key            = "prod/secrets-manager/terraform.tfstate"
    region         = "ap-south-1"
    dynamodb_table = "vauras-terraform-locks"

    encrypt = true
  }

}