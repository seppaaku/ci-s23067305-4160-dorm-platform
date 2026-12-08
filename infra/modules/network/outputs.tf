output "vpc_id" { value = aws_vpc.this.id }
output "public_subnet_ids" { value = aws_subnet.public[*].id }
output "app_subnet_ids" { value = aws_subnet.app[*].id }
output "db_subnet_ids" { value = aws_subnet.db[*].id }
output "app_subnet_cidrs" { value = aws_subnet.app[*].cidr_block }
output "db_subnet_cidrs" { value = aws_subnet.db[*].cidr_block }
output "alb_sg_id" { value = aws_security_group.alb.id }
output "node_sg_id" { value = aws_security_group.node.id }
output "db_sg_id" { value = aws_security_group.db.id }
output "subnet_table" {
  value = {
    for s in concat(aws_subnet.public, aws_subnet.app, aws_subnet.db) :
    s.tags.Name => "${s.cidr_block} (${s.availability_zone})"
  }
}
