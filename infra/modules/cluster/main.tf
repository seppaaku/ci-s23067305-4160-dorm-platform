variable "prefix" { type = string }
variable "region" { type = string }
variable "app_subnet_ids" { type = list(string) }
variable "node_sg_id" { type = string }
variable "instance_profile" { type = string }
variable "server_type" { type = string }
variable "agent_type" { type = string }
variable "agent_min" { type = number }
variable "agent_max" { type = number }
variable "node_cpu_target" { type = number }
variable "token_secret_name" { type = string }
variable "ecr_registry" { type = string }
variable "target_group_arn" { type = string }

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]
  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
}

data "aws_subnet" "app_a" { id = var.app_subnet_ids[0] }

locals {
  server_ip = cidrhost(data.aws_subnet.app_a.cidr_block, 10) # 10.161.11.10
}

# ---------- сервер ----------
resource "aws_launch_template" "server" {
  name_prefix   = "${var.prefix}-k3s-server-"
  image_id      = data.aws_ami.ubuntu.id
  instance_type = var.server_type
  # SG задаётся на aws_instance: при subnet_id + private_ip AWS запрещает SG и в шаблоне, и в инстансе
  iam_instance_profile { name = var.instance_profile }
  monitoring { enabled = true }
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2 # поды (ESO, Fluent Bit) получают роль через IMDSv2
  }
  block_device_mappings {
    device_name = "/dev/sda1"
    ebs {
      volume_size = 30
      volume_type = "gp3"
      encrypted   = true
    }
  }
  user_data = base64encode(templatefile("${path.module}/server.sh.tftpl", {
    prefix       = var.prefix
    region       = var.region
    server_ip    = local.server_ip
    token_secret = var.token_secret_name
    ecr_registry = var.ecr_registry
  }))
}

resource "aws_instance" "server" {
  subnet_id              = var.app_subnet_ids[0]
  private_ip             = local.server_ip
  vpc_security_group_ids = [var.node_sg_id]
  launch_template {
    id      = aws_launch_template.server.id
    version = "$Latest"
  }
  tags = { Name = "${var.prefix}-k3s-server", Role = "k3s-server" }
}

resource "aws_lb_target_group_attachment" "server" {
  target_group_arn = var.target_group_arn
  target_id        = aws_instance.server.id
  port             = 80
}

# ---------- агенты в ASG ----------
resource "aws_launch_template" "agent" {
  name_prefix            = "${var.prefix}-k3s-agent-"
  image_id               = data.aws_ami.ubuntu.id
  instance_type          = var.agent_type
  vpc_security_group_ids = [var.node_sg_id]
  iam_instance_profile { name = var.instance_profile }
  monitoring { enabled = true } # метрики раз в минуту для target tracking и аларма CPU
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }
  block_device_mappings {
    device_name = "/dev/sda1"
    ebs {
      volume_size = 20
      volume_type = "gp3"
      encrypted   = true
    }
  }
  user_data = base64encode(templatefile("${path.module}/agent.sh.tftpl", {
    region       = var.region
    server_ip    = local.server_ip
    token_secret = var.token_secret_name
  }))
}

resource "aws_autoscaling_group" "agents" {
  name                      = "${var.prefix}-agents"
  min_size                  = var.agent_min
  max_size                  = var.agent_max
  desired_capacity          = var.agent_min
  vpc_zone_identifier       = var.app_subnet_ids # две зоны
  target_group_arns         = [var.target_group_arn]
  health_check_type         = "EC2"
  health_check_grace_period = 300
  default_instance_warmup   = 300
  enabled_metrics           = ["GroupInServiceInstances", "GroupDesiredCapacity", "GroupMinSize", "GroupMaxSize"]

  launch_template {
    id      = aws_launch_template.agent.id
    version = aws_launch_template.agent.latest_version
  }

  tag {
    key                 = "Name"
    value               = "${var.prefix}-k3s-agent"
    propagate_at_launch = true
  }
  tag {
    key                 = "Project"
    value               = var.prefix
    propagate_at_launch = true
  }
  tag {
    key                 = "Role"
    value               = "k3s-agent"
    propagate_at_launch = true
  }
  lifecycle {
    ignore_changes = [desired_capacity] # её меняет scaling policy
  }
}

# spiky -> target tracking: ASG держит средний CPU агентов около цели
resource "aws_autoscaling_policy" "cpu" {
  name                   = "${var.prefix}-agents-cpu-target"
  autoscaling_group_name = aws_autoscaling_group.agents.name
  policy_type            = "TargetTrackingScaling"
  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
    target_value = var.node_cpu_target
  }
}

output "server_id" { value = aws_instance.server.id }
output "server_ip" { value = local.server_ip }
output "asg_name" { value = aws_autoscaling_group.agents.name }
