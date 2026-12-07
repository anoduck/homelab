---
title: Terraform AWS VPC
date: "{{date}}"
tags:
  - terraform
  - automation
  - aws
  - vpc
  - amazon-web-services
---
```mermaid
flowchart LR
  you([Your IP /32]) -- "SSH 22" --> igw
  subgraph VPC["VPC (vpc_cidr)"]
    igw[Internet Gateway]
    subgraph pub["Public subnet (AZ a)"]
      ec2["EC2 Debian 12<br/>SG: ssh-in-web-out<br/>IAM instance profile"]
    end
    subgraph priv["Private subnet (AZ a)"]
    end
    rt[Public route table<br/>0.0.0.0/0 to IGW] --- pub
    ep[S3 Gateway Endpoint] --- rt
  end
  ec2 -- "HTTP/HTTPS out" --> igw
  ec2 -- "Get/Put via endpoint" --> s3[(S3 bucket<br/>versioned, SSE AES256)]
```

<script src="https://asciinema.org/a/ZJ2vfDALfiNe2G1z.js" id="asciicast-ZJ2vfDALfiNe2G1z" async="true"></script>
## Using terraform to setup an AWS VPC with S3 storage.

Basically, it's like a Docker-Compose for grown ups. Except, it's not in yaml, it's in a json-ish syntax of it's own, and there are way more configuration variations. 

All the files used in this and more information can be found in the repository: [Terraform-VPC](https://github.com/anoduck/terraform-vpc)

### Version it

In terraform, the first thing you do is declare the version of terraform you are using and which provider your configuration is written for. This is done in the `version.tf` file in the source directory which holds your terraform configuration files.
```terraform
terraform {
  required_version = ">= 1.6"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.37"
    }
  }
}

provider "aws" {
  region = var.region
  default_tags {
    tags = { Project = "homelab-iac", ManagedBy = "terraform" }
  }
}
```
### Getting started with your variables

Next you need to declare your variables that will be used for the remainder of the configuration. This way your language server will pick up on these variables, and your configuration will pass validation.

```terraform
variable "region" {}
variable "vpc_cidr" {}
variable "private_subnet" {}
variable "public_subnet" {}
variable "egress_ports" {}
variable "my_ip" {}
variable "instance_type" {}
variable "bucket_name" {}
```

### Adding your variables

Now that you have the variables declared, you need to define them. Terraform uses a special file extension to designate files containing user-defined/sensitive variables, the `*.tfvars` file extension. This allows you to comfortably avoid hard coding secrets in your configuration files. 

The first thing you will want to do is make sure git ignores the file. We do this by adding the file extension to the git ignore file.

```bash
echo '*.tfvars' >> ./.gitignore
```
OR if you are a fan of [gibo](https://github.com/simonwhitaker/gibo), as we are, then you can simply do

```bash
gibo dump Terraform Emacs Vim Backups >> .gitignore
```
and your gitignore file is ready, along with your source tree, to define those variables.

Terraform variable files are written in a simple `label = value` definition pair.

```tfvars
region         = "us-XXXX-X"
vpc_cidr       = "XXX.XXX.XXX.XXX/16"
private_subnet = "XXX.XXX.XXX.XXX/24"
public_subnet  = "XXX.XXX.XXX.XXX/24"
egress_ports   = ["80", "443"]
my_ip          = "XXX.XXX.XXX.XXX/32"
instance_type  = "t3.micro"
bucket_name    = "homelab-iac"
```

Now it's time for the meat.

### Define your configuration

```terraform
# write the VPC, one public and one private subnet, an internet gateway, and a public route table in main.tf
# ---------------------------------
data "aws_ami" "debian" {
  most_recent = true
  owners      = ["136693071363"] # Debian's official account
  filter {
    name   = "name"
    values = ["debian-12-amd64-*"]
  }
}

resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = true
  tags                 = { Name = "starter-vpc" }
  instance_tenancy     = "default"
}

resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = var.public_subnet
  availability_zone       = "${var.region}a"
  map_public_ip_on_launch = true
}

resource "aws_subnet" "private" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = var.private_subnet
  availability_zone = "${var.region}a"
}

resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.main.id
}

resource "aws_s3_bucket" "terraform-vpc" {
  bucket           = format("%s-%s-%s-an", var.bucket_name, data.aws_caller_identity.current.account_id, var.region)
  bucket_namespace = "account-regional"
}

resource "aws_s3_bucket_public_access_block" "terraform-vpc" {
  bucket                  = aws_s3_bucket.terraform-vpc.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.main.id
  service_name      = "com.amazonaws.${var.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [aws_route_table.public.id]
}

resource "aws_iam_role" "terraform-vpc_instance" {
  name = "terraform-vpc-instance-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "terraform-vpc_s3" {
  name = "app-bucket-access"
  role = aws_iam_role.terraform-vpc_instance.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = aws_s3_bucket.terraform-vpc.arn
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject"]
        Resource = "${aws_s3_bucket.terraform-vpc.arn}/*"
      }
    ]
  })
}

resource "aws_s3_bucket_versioning" "terraform_vpc" {
  bucket = aws_s3_bucket.terraform-vpc.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "terraform_vpc" {
  bucket = aws_s3_bucket.terraform-vpc.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_iam_instance_profile" "terraform-vpc" {
  name = "terraform-vpc-profile"
  role = aws_iam_role.terraform-vpc_instance.name
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

resource "aws_security_group" "viking" {
  vpc_id      = aws_vpc.main.id
  name        = "ssh-in-web-out"
  description = "SSH in from my IP, HTTP/HTTPS out"

  ingress {
    description = "SSH from my IP"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.my_ip]
  }
  
  dynamic "egress" {
    for_each = var.egress_ports
    content {
      from_port   = egress.value
      to_port     = egress.value
      protocol    = "tcp"
      cidr_blocks = ["0.0.0.0/0"]
    }
  }
  
  egress {
    description = "NTP out to Net"
    from_port   = 123
    to_port     = 123
    protocol    = "udp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "SSH in, HTTP Out"
  }
}

resource "aws_key_pair" "me" {
  key_name   = "starter-key"
  public_key = file("~/.ssh/id_ed25519.pub")
}

resource "aws_instance" "main" {
  ami                    = data.aws_ami.debian.id
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.viking.id]
  key_name               = aws_key_pair.me.key_name
  tags                   = { Name = "starter-debian" }
  iam_instance_profile   = aws_iam_instance_profile.terraform-vpc.name
  user_data = <<-EOF
    #!/bin/sh
    apt-get update
    apt-get install -y python3 chrony
    hostnamectl set-hostname starter-debian
  EOF
}

output "instance_ip" {
  value = aws_instance.main.public_ip
}

```
