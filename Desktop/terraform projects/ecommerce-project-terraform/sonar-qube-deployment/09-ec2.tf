variable "sonarqube_instance_type" {
  description = "EC2 size for the SonarQube server"
  type        = string
  default     = "c7i-flex.large"
}

# variable "ssh_allowed_cidr" {
#   description = "Public IPv4 CIDR allowed to SSH to the instance, for example 203.0.113.10/32"
#   type        = string
# }

data "aws_ssm_parameter" "ubuntu_ami" {
  # Canonical's regional parameter always resolves to its current Ubuntu 24.04 LTS AMI.
  name = "/aws/service/canonical/ubuntu/server/noble/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

resource "aws_instance" "sonarqube" {
  ami                         = data.aws_ssm_parameter.ubuntu_ami.value
  instance_type               = var.sonarqube_instance_type
  key_name                    = aws_key_pair.ec2_key.key_name
  subnet_id                   = aws_subnet.sonarqube_subnet.id
  vpc_security_group_ids      = [aws_security_group.sonarqube_sg.id]
  associate_public_ip_address = true

  user_data = templatefile("${path.module}/scripts/bootstrap-sonarqube.sh.tftpl", {
    compose_file_b64 = base64encode(file("${path.module}/scripts/docker-compose.yaml"))
  })

  # The bootstrap installs Docker and pulls images, so the IGW route must exist first.
  depends_on = [
    aws_route.sonarqube_internet_route,
    aws_route_table_association.sonarqube_subnet_association,
  ]

  root_block_device {
    volume_type           = "gp3"
    volume_size           = 30
    encrypted             = true
    delete_on_termination = true
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  dynamic "credit_specification" {
    for_each = startswith(var.sonarqube_instance_type, "t") ? [true] : []

    content {
      cpu_credits = "standard"
    }
  }

  lifecycle {
    # Resolve the latest Ubuntu AMI for creation, but don't replace a running
    # SonarQube host just because Canonical publishes a newer AMI later.
    ignore_changes = [ami]
  }

  tags = {
    Name = "SonarQube EC2"
  }
}

output "sonarqube_public_ip" {
  description = "Current dynamic public IPv4 address for the SonarQube Namecheap A record"
  value       = aws_instance.sonarqube.public_ip
}

output "sonarqube_url" {
  description = "SonarQube URL configured by the Docker Compose file"
  value       = "https://sonar.cloudwithpeter.site"
}
