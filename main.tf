provider "aws" {
  region = "us-east-1"
}

data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }
}

//Security groups
resource "aws_security_group" "mi-sg-ec2" {
  name        = "mi-security-group-terraform-ec2"
  description = "Security group para instancias EC2"
  vpc_id      = "vpc-00bcb1320604676e9"
}

resource "aws_vpc_security_group_ingress_rule" "entrada_http_desde_elb" {
  security_group_id            = aws_security_group.mi-sg-ec2.id
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  referenced_security_group_id = aws_security_group.mi-sg-elb.id
}

resource "aws_vpc_security_group_egress_rule" "salida_internet_ec2" {
  security_group_id = aws_security_group.mi-sg-ec2.id
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_security_group" "mi-sg-elb" {
  name        = "mi-security-group-terraform-elb"
  description = "Security group para load balancer"
  vpc_id      = "vpc-00bcb1320604676e9"
}

resource "aws_vpc_security_group_ingress_rule" "entrada_http_elb" {
  security_group_id = aws_security_group.mi-sg-elb.id
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_egress_rule" "salida_elb_a_ec2" {
  security_group_id            = aws_security_group.mi-sg-elb.id
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  referenced_security_group_id = aws_security_group.mi-sg-ec2.id
}

//Balanceador
resource "aws_lb" "mi-alb" {
  name               = "mi-alb-terraform"
  internal           = false
  load_balancer_type = "application"
  ip_address_type    = "ipv4"
  security_groups    = [aws_security_group.mi-sg-elb.id]
  subnets = [
    "subnet-0aaa64d3ab462b611",
    "subnet-03c23b5eaf595c78e",
    "subnet-02d064ab71405a35e",
    "subnet-00e28917cbe7af259",
    "subnet-0e2e386cc67409570",
  ]

  tags = {
    Name = "mi-alb-balanceador"
  }
}

//target group
resource "aws_lb_target_group" "mi-target-group" {
  name                          = "mi-target-group-terraform"
  port                          = 80
  protocol                      = "HTTP"
  protocol_version              = "HTTP1"
  target_type                   = "instance"
  vpc_id                        = "vpc-00bcb1320604676e9"
  load_balancing_algorithm_type = "round_robin"

  health_check {
    enabled             = true
    protocol            = "HTTP"
    port                = 80
    path                = "/health.html"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 2
    matcher             = "200"
  }

  tags = {
    Name = "mi-target-group-terraform"
  }
}
//Listener
resource "aws_lb_listener" "mi-listener" {
  load_balancer_arn = aws_lb.mi-alb.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.mi-target-group.arn
  }
}

//Instancias EC2
resource "aws_instance" "instancias_elb" {
  count                  = 3
  ami                    = data.aws_ami.amazon_linux.id
  instance_type          = "t3.micro"
  key_name               = "mi-segunda-laves-bl"
  vpc_security_group_ids = [aws_security_group.mi-sg-ec2.id]

  subnet_id = [
    "subnet-0aaa64d3ab462b611",
    "subnet-03c23b5eaf595c78e",
    "subnet-02d064ab71405a35e",
  ][count.index]

  user_data = <<-EOT
    #!/bin/bash
    set -e
    dnf update -y
    dnf install -y httpd git
    systemctl enable --now httpd

    git clone https://github.com/edison-89/app-web-cloud.git /tmp/aplicacion
    cp -r /tmp/aplicacion/. /var/www/html/
    sed -i "s/HOSTNAME/$(hostname)/g" /var/www/html/index.html

    echo "OK" > /var/www/html/health.html
    chmod -R 755 /var/www/html
  EOT

  tags = {
    Name = "instancia-elb-${count.index + 1}"
  }
}

resource "aws_lb_target_group_attachment" "mi-target-group-attachment" {
  count            = 3
  target_group_arn = aws_lb_target_group.mi-target-group.arn
  target_id        = aws_instance.instancias_elb[count.index].id
  port             = 80
}