resource "aws_internet_gateway" "gw" {
  vpc_id = aws_vpc.sonarqube_vpc.id

  tags = {
    Name = "sonarqube-igw"
  }
}
