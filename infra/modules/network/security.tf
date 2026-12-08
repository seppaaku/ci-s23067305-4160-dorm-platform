resource "aws_security_group" "alb" {
  name        = "${var.prefix}-alb-sg"
  description = "ALB: 80/443 from the internet"
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${var.prefix}-alb-sg" }
}

resource "aws_security_group" "node" {
  name        = "${var.prefix}-node-sg"
  description = "k3s nodes: HTTP only from the ALB, cluster traffic only between nodes"
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${var.prefix}-node-sg" }
}

resource "aws_security_group" "db" {
  name        = "${var.prefix}-db-sg"
  description = "PostgreSQL: 5432 only from k3s nodes and the other DB server"
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${var.prefix}-db-sg" }
}

# --- ALB ---
resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTP from internet (redirected to HTTPS)"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}
resource "aws_vpc_security_group_ingress_rule" "alb_https" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTPS from internet"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}
resource "aws_vpc_security_group_egress_rule" "alb_to_nodes" {
  security_group_id            = aws_security_group.alb.id
  description                  = "Forward to Traefik on nodes"
  referenced_security_group_id = aws_security_group.node.id
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
}

# --- k3s nodes ---
resource "aws_vpc_security_group_ingress_rule" "node_from_alb" {
  security_group_id            = aws_security_group.node.id
  description                  = "Traefik ingress only from the ALB"
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
}
resource "aws_vpc_security_group_ingress_rule" "node_from_node" {
  security_group_id            = aws_security_group.node.id
  description                  = "k3s: API 6443, kubelet 10250, flannel VXLAN 8472/udp between nodes"
  referenced_security_group_id = aws_security_group.node.id
  ip_protocol                  = "-1"
}
resource "aws_vpc_security_group_egress_rule" "node_out" {
  security_group_id = aws_security_group.node.id
  description       = "Egress via NAT: apt, ECR, S3, Secrets Manager, SSM, CloudWatch; and to DB"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# --- DB ---
resource "aws_vpc_security_group_ingress_rule" "db_from_nodes" {
  security_group_id            = aws_security_group.db.id
  description                  = "PostgreSQL from app tier only"
  referenced_security_group_id = aws_security_group.node.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}
resource "aws_vpc_security_group_ingress_rule" "db_exporter_from_nodes" {
  security_group_id            = aws_security_group.db.id
  description                  = "postgres_exporter scraped by Prometheus in the cluster"
  referenced_security_group_id = aws_security_group.node.id
  ip_protocol                  = "tcp"
  from_port                    = 9187
  to_port                      = 9187
}
resource "aws_vpc_security_group_ingress_rule" "db_replication" {
  security_group_id            = aws_security_group.db.id
  description                  = "Streaming replication between primary and replica"
  referenced_security_group_id = aws_security_group.db.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}
resource "aws_vpc_security_group_egress_rule" "db_out" {
  security_group_id = aws_security_group.db.id
  description       = "Egress via NAT: apt, S3 backups, EC2 snapshots, Secrets Manager, SSM, CloudWatch"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}
