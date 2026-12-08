variable "prefix" { type = string }
variable "region" { type = string }
variable "db_subnet_ids" { type = list(string) }
variable "db_sg_id" { type = string }
variable "app_subnet_cidrs" { type = list(string) }
variable "db_subnet_cidrs" { type = list(string) }
variable "instance_type" { type = string }
variable "instance_profile" { type = string }
variable "app_secret_name" { type = string }
variable "data_bucket" { type = string }
variable "backup_retention_days" { type = number }
variable "password_min_length" { type = number }

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]
  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
}

locals {
  nodes = {
    primary = { idx = 0, ip = cidrhost(var.db_subnet_cidrs[0], 10) } # 10.161.21.10, us-east-1a
    replica = { idx = 1, ip = cidrhost(var.db_subnet_cidrs[1], 10) } # 10.161.22.10, us-east-1b
  }
}

resource "aws_launch_template" "db" {
  name_prefix   = "${var.prefix}-db-"
  image_id      = data.aws_ami.ubuntu.id
  instance_type = var.instance_type
  # SG задаётся на aws_instance (см. комментарий в модуле cluster)
  iam_instance_profile { name = var.instance_profile }
  monitoring { enabled = true }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required" # IMDSv2
    http_put_response_hop_limit = 1
  }

  block_device_mappings {
    device_name = "/dev/sda1" # диск ОС
    ebs {
      volume_size           = 12
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }

  # В user data нет ни одного секрета: только имя секрета, IP и настройки
  user_data = base64encode(templatefile("${path.module}/db.sh.tftpl", {
    prefix         = var.prefix
    region         = var.region
    primary_ip     = local.nodes.primary.ip
    replica_ip     = local.nodes.replica.ip
    app_cidrs      = var.app_subnet_cidrs
    db_cidrs       = var.db_subnet_cidrs
    secret_name    = var.app_secret_name
    bucket         = var.data_bucket
    retention_days = var.backup_retention_days
    pw_min_len     = var.password_min_length
  }))

  tag_specifications {
    resource_type = "instance"
    tags          = { Tier = "db" }
  }
}

resource "aws_instance" "db" {
  for_each               = local.nodes
  subnet_id              = var.db_subnet_ids[each.value.idx]
  private_ip             = each.value.ip
  vpc_security_group_ids = [var.db_sg_id]
  launch_template {
    id      = aws_launch_template.db.id
    version = "$Latest"
  }
  tags = { Name = "${var.prefix}-pg-${each.key}", Role = each.key }
}

# Отдельный диск под данные (не диск ОС), зашифрован
resource "aws_ebs_volume" "data" {
  for_each          = local.nodes
  availability_zone = aws_instance.db[each.key].availability_zone
  size              = 10
  type              = "gp3"
  encrypted         = true
  tags              = { Name = "${var.prefix}-pgdata-${each.key}", Purpose = "pgdata" }
}

resource "aws_volume_attachment" "data" {
  for_each                       = local.nodes
  device_name                    = "/dev/sdf" # на Nitro виден как /dev/nvme1n1
  volume_id                      = aws_ebs_volume.data[each.key].id
  instance_id                    = aws_instance.db[each.key].id
  stop_instance_before_detaching = true
}

output "primary_ip" { value = local.nodes.primary.ip }
output "replica_ip" { value = local.nodes.replica.ip }
output "instance_ids" { value = { for k, v in aws_instance.db : k => v.id } }
