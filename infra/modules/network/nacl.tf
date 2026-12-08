resource "aws_network_acl" "db" {
  vpc_id     = aws_vpc.this.id
  subnet_ids = aws_subnet.db[*].id
  tags       = { Name = "${var.prefix}-db-nacl" }

  # ---- inbound ----
  dynamic "ingress" { # 5432 и 9187 только из app-подсетей
    for_each = { for i, c in aws_subnet.app[*].cidr_block : i => c }
    content {
      rule_no    = 100 + ingress.key * 10
      action     = "allow"
      protocol   = "tcp"
      cidr_block = ingress.value
      from_port  = 5432
      to_port    = 5432
    }
  }
  dynamic "ingress" {
    for_each = { for i, c in aws_subnet.app[*].cidr_block : i => c }
    content {
      rule_no    = 120 + ingress.key * 10
      action     = "allow"
      protocol   = "tcp"
      cidr_block = ingress.value
      from_port  = 9187
      to_port    = 9187
    }
  }
  dynamic "ingress" { # репликация между db-подсетями
    for_each = { for i, c in aws_subnet.db[*].cidr_block : i => c }
    content {
      rule_no    = 140 + ingress.key * 10
      action     = "allow"
      protocol   = "tcp"
      cidr_block = ingress.value
      from_port  = 5432
      to_port    = 5432
    }
  }
  # Явный запрет 5432/9187 из любых других сетей (в том числе public-уровня).
  # Нужен, потому что правило 200 ниже открывает 1024-65535, а 5432 и 9187 попадают в этот диапазон.
  ingress {
    rule_no    = 180
    action     = "deny"
    protocol   = "tcp"
    cidr_block = "0.0.0.0/0"
    from_port  = 5432
    to_port    = 5432
  }
  ingress {
    rule_no    = 185
    action     = "deny"
    protocol   = "tcp"
    cidr_block = "0.0.0.0/0"
    from_port  = 9187
    to_port    = 9187
  }
  ingress { # ответы на исходящие соединения (apt, S3, SSM, репликация)
    rule_no    = 200
    action     = "allow"
    protocol   = "tcp"
    cidr_block = "0.0.0.0/0"
    from_port  = 1024
    to_port    = 65535
  }

  # ---- outbound ----
  egress {
    rule_no    = 100
    action     = "allow"
    protocol   = "tcp"
    cidr_block = "0.0.0.0/0"
    from_port  = 443
    to_port    = 443
  }
  egress {
    rule_no    = 110
    action     = "allow"
    protocol   = "tcp"
    cidr_block = "0.0.0.0/0"
    from_port  = 80
    to_port    = 80
  }
  egress {
    rule_no    = 120
    action     = "allow"
    protocol   = "tcp"
    cidr_block = var.vpc_cidr
    from_port  = 5432
    to_port    = 5432
  }
  egress { # ответы клиентам внутри VPC
    rule_no    = 130
    action     = "allow"
    protocol   = "tcp"
    cidr_block = var.vpc_cidr
    from_port  = 1024
    to_port    = 65535
  }
}
