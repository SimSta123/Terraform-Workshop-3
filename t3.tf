terraform {
  # Der AWS-Provider ermöglicht Terraform, Ressourcen in AWS zu verwalten.
  required_providers {
    aws = {
      # Den AWS-Provider von HashiCorp aus der Terraform Registry beziehen.
      source = "hashicorp/aws"
    }
  }
  cloud {
    organization = "Terraform_Workshop-W3"

    workspaces {
      name = "terraform-workshop3"
    }
  }
}

# Konfiguriert den AWS-Provider.
# Zugangsdaten kommen aus den PowerShell-Umgebungsvariablen.
provider "aws" {
  # AWS-Region festlegen.
  region = "us-east-1"
}

# Der Adressbereich umfasst die privaten IP-Adressen unserer VPC
resource "aws_vpc" "web" {
  # Legt den privaten IPv4-Adressbereich der VPC fest (10.0.0.0 bis 10.0.255.255).
  cidr_block = "10.0.0.0/16"

  # Aktiviert die DNS-Auflösung über den AWS-DNS-Resolver in der VPC.
  enable_dns_support = true

  # Ermöglicht einen öffentlichen DNS-Namen für EC2-Instanzen mit öffentlicher IP-Adresse.
  enable_dns_hostnames = true

  tags = {
    Name = "terraform-vpc"
  }
}

# Das Internetgateway verbindet das VPC mit dem Internet
resource "aws_internet_gateway" "web" {
  vpc_id = aws_vpc.web.id

  tags = {
    Name = "terraform-igw"
  }
}

# Die eigene Routingtabelle erstellen
resource "aws_route_table" "web" {
  vpc_id = aws_vpc.web.id

  # Ziele außerhalb unseres Netzwerks werden über das Gateway erreicht
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.web.id
  }

  tags = {
    Name = "terraform-public-routes"
  }
}

# Die verfügbaren Availability Zones in der eingestellten AWS-Region abfragen.
data "aws_availability_zones" "available" {
  state = "available"
}

# Der Load Balancer benötigt zwei Subnetze in unterschiedlichen Availability Zones.
resource "aws_subnet" "web" {
  count = 2

  vpc_id = aws_vpc.web.id
  # Leitet aus dem VPC-Adressbereich die Subnetze 10.0.1.0/24 und 10.0.2.0/24 ab.
  cidr_block = cidrsubnet(aws_vpc.web.cidr_block, 8, count.index + 1)
  availability_zone = data.aws_availability_zones.available.names[count.index]

  tags = {
    Name = "terraform-subnet-${count.index + 1}"
  }
}

# Beide Subnetze verwenden die öffentliche Routingtabelle mit Zugang zum Internet-Gateway.
resource "aws_route_table_association" "web" {
  count = length(aws_subnet.web)

  subnet_id      = aws_subnet.web[count.index].id
  route_table_id = aws_route_table.web.id
}

# Die Security Group des Load Balancers erlaubt öffentliche HTTP-Anfragen auf Port 80.
resource "aws_security_group" "alb" {
  name_prefix = "terraform-alb-"
  description = "Public HTTP access to the load balancer"
  vpc_id      = aws_vpc.web.id

  # Erlaubt eingehende HTTP-Verbindungen auf TCP-Port 80 von jeder IPv4-Adresse.
  ingress {
    description = "HTTP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# Die Webserver akzeptieren HTTP-Anfragen von der Security Group des Load Balancers.
resource "aws_security_group" "web" {
  name_prefix = "terraform-web-"
  description = "Allow HTTP access"
  vpc_id      = aws_vpc.web.id

  # Erlaubt eingehenden TCP-Verkehr auf Port 80 von der Security Group des Load Balancers.
  ingress {
    description = "HTTP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    security_groups = [aws_security_group.alb.id]
  }

  # Erlaubt ausgehenden Verkehr zu allen IPv4-Adressen, etwa für Paketupdates.
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1" # Erlaubt alle Protokolle und Ports.
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# Der Load Balancer darf die Webserver über TCP-Port 80 erreichen.
resource "aws_vpc_security_group_egress_rule" "alb_to_web" {
  security_group_id            = aws_security_group.alb.id
  referenced_security_group_id = aws_security_group.web.id
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
}

# Die Owner-ID beschränkt die Auswahl auf den Ubuntu-Herausgeber Canonical.
data "aws_ami" "ubuntu" {
  # Wählt das zuletzt erstellte AMI aus, das alle Filter erfüllt.
  most_recent = true
  # Beschränkt die AMI-Suche auf Images des Ubuntu-Herausgebers Canonical (AWS-Konto 099720109477).
  owners = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }
}

# Pro Subnetz eine EC2-Instanz mit Ubuntu und Apache starten.
resource "aws_instance" "web" {
  count = length(aws_subnet.web)

  ami                    = data.aws_ami.ubuntu.id
  instance_type          = "t2.micro"
  subnet_id              = aws_subnet.web[count.index].id
  vpc_security_group_ids = [aws_security_group.web.id]

  # Die öffentliche IP ermöglicht den Zugriff auf die Ubuntu-Paketquellen über das Internet-Gateway.
  associate_public_ip_address = true
  user_data_replace_on_change = true

  # Die öffentliche Route muss bereitstehen, bevor die Ressource erstellt wird.
  depends_on = [aws_route_table_association.web]

  # Das Startskript installiert Apache und zeigt auf der Startseite die Nummer der Instanz an.
  user_data = <<-EOF
    #!/bin/bash
    sudo apt-get update
    sudo apt-get install -y apache2
    sudo systemctl start apache2
    sudo systemctl enable apache2
    echo "<h1>Hello World from instance ${count.index + 1}</h1>" | sudo tee /var/www/html/index.html
  EOF

  tags = {
    Name = "terraform-apache-${count.index + 1}"
  }
}

# Den öffentlichen Application Load Balancer mit beiden Subnetzen verbinden.
resource "aws_lb" "web" {
  name               = "terraform-workshop3-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = aws_subnet.web[*].id

  # Die öffentliche Route muss bereitstehen, bevor die Ressource erstellt wird.
  depends_on = [aws_route_table_association.web]
}

# Die Target Group legt fest, dass die EC2-Instanzen über HTTP auf Port 80 angesprochen werden.
resource "aws_lb_target_group" "web" {
  name        = "terraform-workshop3-web"
  port        = 80
  protocol    = "HTTP"
  target_type = "instance"
  vpc_id      = aws_vpc.web.id

  # Der Load Balancer prüft über die Startseite, ob der Webserver erreichbar ist.
  health_check {
    path = "/"
  }
}

# Beide EC2-Instanzen als Ziele in der Target Group registrieren.
resource "aws_lb_target_group_attachment" "web" {
  count = length(aws_instance.web)

  target_group_arn = aws_lb_target_group.web.arn
  target_id        = aws_instance.web[count.index].id
  port             = 80
}

# Der Listener nimmt HTTP-Anfragen auf Port 80 an und leitet sie an die Target Group weiter.
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.web.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web.arn
  }
}

# Den öffentlichen DNS-Namen des Load Balancers ausgeben.
output "load_balancer_dns" {
  description = "Öffentlicher DNS-Name des Application Load Balancers"
  value       = aws_lb.web.dns_name
}

# Den Link für den Browser aus dem DNS-Namen zusammensetzen.
output "website_url" {
  value = "http://${aws_lb.web.dns_name}"
}
