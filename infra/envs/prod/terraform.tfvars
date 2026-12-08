# ---- personal variant (CSS4005) ----
prefix                  = "ci-s23067305-4160"
vpc_cidr                = "10.161.0.0/16"
traffic_pattern         = "spiky"
rpo_minutes             = 60
rto_minutes             = 60
monthly_budget_usd      = 25
db_engine               = "postgresql"
clickhouse_required     = false
cluster                 = "k3s-on-autoscaled-vms"
hpa_cpu_target          = 50
password_min_length     = 13
password_require_symbol = false
alert_cpu_pct           = 70
alert_5xx_per_min       = 5
backup_retention_days   = 7

# ---- environment (no secrets here) ----
region               = "us-east-1"
enable_budget        = false # Learner Lab: spend counter instead
node_cpu_target      = 60
alert_email          = "talgat.akbulatov.000@gmail.com"
instance_profile     = "LabInstanceProfile"
server_instance_type = "t3.medium"
agent_instance_type  = "t3.small"
agent_min            = 2
agent_max            = 4
db_instance_type     = "t3.micro"
