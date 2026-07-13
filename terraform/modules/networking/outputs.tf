output "vpc_id" { value = aws_vpc.main.id }
output "public_subnet_a_id" { value = aws_subnet.public_a.id }
output "public_subnet_b_id" { value = aws_subnet.public_b.id }
output "public_subnet_ids" { value = [aws_subnet.public_a.id, aws_subnet.public_b.id] }
output "app_sg_id" { value = aws_security_group.app.id }
output "db_sg_id" { value = aws_security_group.db.id }
output "cache_sg_id" { value = aws_security_group.cache.id }
output "igw_id" { value = aws_internet_gateway.main.id }
