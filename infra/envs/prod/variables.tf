variable "prefix" { type = string }
variable "region" { type = string }
variable "vpc_cidr" { type = string }
variable "traffic_pattern" { type = string }
variable "rpo_minutes" { type = number }
variable "rto_minutes" { type = number }
variable "monthly_budget_usd" { type = number }
variable "enable_budget" {
  type        = bool
  description = "Learner Lab blocks AWS Budgets; true in a real account"
}
variable "db_engine" { type = string }
variable "clickhouse_required" { type = bool }
variable "cluster" { type = string }
variable "hpa_cpu_target" { type = number }
variable "node_cpu_target" {
  type        = number
  description = "ASG target tracking (spiky -> target tracking)"
}
variable "password_min_length" { type = number }
variable "password_require_symbol" { type = bool }
variable "alert_cpu_pct" { type = number }
variable "alert_5xx_per_min" { type = number }
variable "backup_retention_days" { type = number }
variable "alert_email" { type = string }
variable "instance_profile" { type = string }
variable "server_instance_type" { type = string }
variable "agent_instance_type" { type = string }
variable "agent_min" { type = number }
variable "agent_max" { type = number }
variable "db_instance_type" { type = string }
