variable "prefix" { type = string }
variable "password_min_length" { type = number }
variable "password_require_symbol" { type = bool }

locals {
  pw_length = max(var.password_min_length, 24)
}

resource "random_password" "db" {
  for_each    = toset(["admin", "app_rw", "app_ro", "replicator", "monitor", "grafana"])
  length      = local.pw_length
  special     = var.password_require_symbol
  min_upper   = 2
  min_lower   = 2
  min_numeric = 2
}

resource "random_password" "secret_key" {
  length  = 48 # приложение требует >= 32
  special = false
}

resource "random_password" "k3s_token" {
  length  = 48
  special = false
}

resource "aws_secretsmanager_secret" "app" {
  name                    = "${var.prefix}/app"
  description             = "App SECRET_KEY and all PostgreSQL users"
  recovery_window_in_days = 0 # destroy + apply должен пересоздать секрет с тем же именем
}

resource "aws_secretsmanager_secret_version" "app" {
  secret_id = aws_secretsmanager_secret.app.id
  secret_string = jsonencode({
    SECRET_KEY             = random_password.secret_key.result
    DB_ADMIN_PASSWORD      = random_password.db["admin"].result
    DB_PASSWORD            = random_password.db["app_rw"].result
    DB_RO_PASSWORD         = random_password.db["app_ro"].result
    DB_REPL_PASSWORD       = random_password.db["replicator"].result
    DB_MONITOR_PASSWORD    = random_password.db["monitor"].result
    GRAFANA_ADMIN_PASSWORD = random_password.db["grafana"].result
  })
  lifecycle {
    ignore_changes = [secret_string] # после ротации Terraform не должен вернуть старый пароль
  }
}

resource "aws_secretsmanager_secret" "k3s_token" {
  name                    = "${var.prefix}/k3s-token"
  description             = "k3s cluster join token, read by nodes at boot"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "k3s_token" {
  secret_id     = aws_secretsmanager_secret.k3s_token.id
  secret_string = random_password.k3s_token.result
}

output "app_secret_name" { value = aws_secretsmanager_secret.app.name }
output "app_secret_arn" { value = aws_secretsmanager_secret.app.arn }
output "k3s_token_secret_name" { value = aws_secretsmanager_secret.k3s_token.name }
output "k3s_token_secret_arn" { value = aws_secretsmanager_secret.k3s_token.arn }
