resource "aws_subnet" "sonarqube_subnet" {
  vpc_id                  = aws_vpc.sonarqube_vpc.id
  cidr_block              = "10.0.0.0/24"
  availability_zone       = data.aws_availability_zones.available.names[0]
  map_public_ip_on_launch = true

  tags = {
    Name = "public-subnet-01"
  }
}

resource "aws_route_table_association" "sonarqube_subnet_association" {
  subnet_id      = aws_subnet.sonarqube_subnet.id
  route_table_id = data.aws_route_table.default.id
}



