terraform {
  required_version = ">= 1.10"
  required_providers {
    aws    = { source = "hashicorp/aws", version = "~> 5.0" }
    random = { source = "hashicorp/random", version = "~> 3.6" }
    tls    = { source = "hashicorp/tls", version = "~> 4.0" }
  }
  # State содержит сгенерированные пароли, поэтому хранится только здесь:
  # шифрование, версии, закрытый доступ, блокировка через lock-файл. В git не попадает.
  backend "s3" {
    bucket       = "ci-s23067305-4160-tfstate"
    key          = "prod/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = var.region
  default_tags {
    tags = {
      Project   = var.prefix
      Owner     = "s23067305"
      ManagedBy = "terraform"
    }
  }
}
