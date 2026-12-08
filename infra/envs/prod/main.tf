module "network" {
  source   = "../../modules/network"
  prefix   = var.prefix
  vpc_cidr = var.vpc_cidr
}

module "storage" {
  source                = "../../modules/storage"
  prefix                = var.prefix
  backup_retention_days = var.backup_retention_days
}

module "secrets" {
  source                  = "../../modules/secrets"
  prefix                  = var.prefix
  password_min_length     = var.password_min_length
  password_require_symbol = var.password_require_symbol
}

module "iam" {
  source             = "../../modules/iam"
  data_bucket_arn    = module.storage.data_bucket_arn
  ecr_repository_arn = module.storage.ecr_repository_arn
  secret_arns        = [module.secrets.app_secret_arn, module.secrets.k3s_token_secret_arn]
}

module "lb" {
  source            = "../../modules/lb"
  prefix            = var.prefix
  vpc_id            = module.network.vpc_id
  public_subnet_ids = module.network.public_subnet_ids
  alb_sg_id         = module.network.alb_sg_id
  logs_bucket       = module.storage.alb_logs_bucket
  depends_on        = [module.storage] # bucket policy для логов должна появиться раньше ALB
}

module "database" {
  source                = "../../modules/database"
  prefix                = var.prefix
  region                = var.region
  db_subnet_ids         = module.network.db_subnet_ids
  db_sg_id              = module.network.db_sg_id
  app_subnet_cidrs      = module.network.app_subnet_cidrs
  db_subnet_cidrs       = module.network.db_subnet_cidrs
  instance_type         = var.db_instance_type
  instance_profile      = var.instance_profile
  app_secret_name       = module.secrets.app_secret_name
  data_bucket           = module.storage.data_bucket
  backup_retention_days = var.backup_retention_days
  password_min_length   = var.password_min_length
  depends_on            = [module.network, module.secrets, module.monitoring]
}

module "cluster" {
  source            = "../../modules/cluster"
  prefix            = var.prefix
  region            = var.region
  app_subnet_ids    = module.network.app_subnet_ids
  node_sg_id        = module.network.node_sg_id
  instance_profile  = var.instance_profile
  server_type       = var.server_instance_type
  agent_type        = var.agent_instance_type
  agent_min         = var.agent_min
  agent_max         = var.agent_max
  node_cpu_target   = var.node_cpu_target
  token_secret_name = module.secrets.k3s_token_secret_name
  ecr_registry      = split("/", module.storage.ecr_repository_url)[0]
  target_group_arn  = module.lb.target_group_arn
  depends_on        = [module.network, module.secrets]
}

module "monitoring" {
  source             = "../../modules/monitoring"
  prefix             = var.prefix
  region             = var.region
  alert_email        = var.alert_email
  alert_cpu_pct      = var.alert_cpu_pct
  alert_5xx_per_min  = var.alert_5xx_per_min
  log_retention_days = var.backup_retention_days
  monthly_budget_usd = var.monthly_budget_usd
  enable_budget      = var.enable_budget
  alb_arn_suffix     = module.lb.alb_arn_suffix
  tg_arn_suffix      = module.lb.target_group_arn_suffix
  asg_name           = "${var.prefix}-agents"   # имя известно заранее, чтобы не было цикла
}
