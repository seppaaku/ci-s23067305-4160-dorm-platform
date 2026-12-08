variable "data_bucket_arn" { type = string }
variable "ecr_repository_arn" { type = string }
variable "secret_arns" { type = list(string) }

# k3s-ноды: pull своего образа, свои секреты, свой префикс бакета, логи
data "aws_iam_policy_document" "node" {
  statement {
    sid       = "EcrAuth"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }
  statement {
    sid       = "EcrPullOwnRepo"
    actions   = ["ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer", "ecr:BatchCheckLayerAvailability"]
    resources = [var.ecr_repository_arn]
  }
  statement {
    sid       = "AttachmentsOwnPrefix"
    actions   = ["s3:GetObject", "s3:PutObject"]
    resources = ["${var.data_bucket_arn}/items/*"]
  }
  statement {
    sid       = "HeadBucketForReadiness"
    actions   = ["s3:ListBucket"]
    resources = [var.data_bucket_arn]
  }
  statement {
    sid       = "OwnSecretsOnly"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = var.secret_arns
  }
  statement {
    sid       = "ShipLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams"]
    resources = ["arn:aws:logs:*:*:log-group:/ci-s23067305-4160/*"]
  }
}

# PostgreSQL VM: бэкапы в свой префикс, снапшоты только своих дисков, свои секреты
data "aws_iam_policy_document" "db" {
  statement {
    sid       = "BackupsOwnPrefix"
    actions   = ["s3:PutObject", "s3:GetObject"]
    resources = ["${var.data_bucket_arn}/backups/*"]
  }
  statement {
    sid       = "ListBackups"
    actions   = ["s3:ListBucket"]
    resources = [var.data_bucket_arn]
    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["backups/*"]
    }
  }
  statement {
    sid       = "SnapshotsOfProjectVolumes"
    actions   = ["ec2:CreateSnapshot", "ec2:DeleteSnapshot", "ec2:CreateTags"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/Project"
      values   = ["ci-s23067305-4160"]
    }
  }
  statement {
    sid       = "DescribeForSnapshots"
    actions   = ["ec2:DescribeVolumes", "ec2:DescribeSnapshots"]
    resources = ["*"]
  }
  statement {
    sid       = "OwnSecretsOnly"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [var.secret_arns[0]]
  }
  statement {
    sid       = "ShipLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams"]
    resources = ["arn:aws:logs:*:*:log-group:/ci-s23067305-4160/*"]
  }
}

output "node_policy_json" { value = data.aws_iam_policy_document.node.json }
output "db_policy_json" { value = data.aws_iam_policy_document.db.json }
