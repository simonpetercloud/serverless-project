variable "key_pair_name" {
  description = "SonarQube EC2 key pair name; Terraform saves the matching private key as a local PEM file"
  type        = string
  default     = "sonarqube-ec2-key"
}

resource "tls_private_key" "ssh_key" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "aws_key_pair" "ec2_key" {
  key_name   = var.key_pair_name
  public_key = tls_private_key.ssh_key.public_key_openssh

  tags = {
    Name = var.key_pair_name
  }
}

# Private key saved locally (git-ignored) so you can SSH into instances
resource "local_sensitive_file" "ec2_private_key" {
  content         = tls_private_key.ssh_key.private_key_pem
  filename        = "${path.module}/${var.key_pair_name}.pem"
  file_permission = "0600"
}
