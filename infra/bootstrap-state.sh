#!/usr/bin/env bash
# Создаёт бакет для state: версии, шифрование, без публичного доступа.
# Бакет живёт вне Terraform, чтобы destroy не удалил сам state.
set -euo pipefail
BUCKET="${1:-ci-s23067305-4160-tfstate}"
REGION="${AWS_DEFAULT_REGION:-us-east-1}"
aws s3api create-bucket --bucket "$BUCKET" --region "$REGION" 2>/dev/null || echo "bucket exists"
aws s3api put-bucket-versioning --bucket "$BUCKET" --versioning-configuration Status=Enabled
aws s3api put-bucket-encryption --bucket "$BUCKET" --server-side-encryption-configuration \
  '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
aws s3api put-public-access-block --bucket "$BUCKET" --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
echo "state bucket ready: s3://$BUCKET"
