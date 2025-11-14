####----------------------------------------------------------------------------------
## Provider block added, Use the Amazon Web Services (AWS) provider to interact with the many resources supported by AWS.
####----------------------------------------------------------------------------------
provider "aws" {
  region = "us-east-1"
}

locals {
  environment = "test-app"
  label_order = ["name", "environment"]
  name = "clouddrove"
}

# module "vpc" {
#   source = "terraform-aws-modules/vpc/aws"

#   name                 = "example"
#   cidr                 = "172.18.0.0/16"
#   azs                  = ["us-east-1a", "us-east-1b", "us-east-1c"]
#   private_subnets      = ["172.18.64.0/20", "172.18.80.0/20", "172.18.96.0/20"]
#   public_subnets       = ["172.18.128.0/20", "172.18.144.0/20", "172.18.160.0/20"]
#   enable_dns_hostnames = true
# }

resource "aws_network_interface" "this" {
  security_groups   = [module.security_group.security_group_id]
  subnet_id         = module.subnets.public_subnet_id[0]
  source_dest_check = false
  description       = "ENI for NAT instance"
  # tags              = local.common_tags
}

##############################################
# VPC MODULE
##############################################
module "vpc" {
  source  = "clouddrove/vpc/aws"
  version = "2.0.0"

  name        = local.name
  environment = local.environment
  cidr_block  = "10.0.0.0/16"
  
}

##############################################
# SUBNET MODULE (Public + Private)
##############################################
module "subnets" {
  source  = "clouddrove/subnet/aws"
  version = "2.0.0"

  enable             = true
  name               = local.name
  environment        = local.environment
  vpc_id             = module.vpc.vpc_id
  type               = "public-private"
  cidr_block         = module.vpc.vpc_cidr_block
  igw_id             = module.vpc.igw_id
  availability_zones = ["us-east-1a", "us-east-1b"]
  
}





############################################################
# NAT SECURITY GROUP (Converted from inline resources)
############################################################
module "security_group" {
  source  = "clouddrove/security-group/aws"
  version = "2.0.0"

  name        = local.name
  environment = local.environment
  vpc_id      = module.vpc.vpc_id
  enable      = true

  new_sg_ingress_rules_with_cidr_blocks = [
    {
      rule_count  = 1
      from_port   = 0
      to_port     = 0
      protocol    = "-1"
      cidr_blocks = module.subnets.private_subnet_cidrs
      description = "Allow all inbound from private subnets"
    },
    {
      rule_count  = 2
      from_port   = 80
      to_port     = 80
      protocol    = "tcp"
      cidr_blocks = ["0.0.0.0/0"]
      description = "Allow HTTP from anywhere"
    }
  ]

  new_sg_egress_rules_with_cidr_blocks = [
    {
      rule_count  = 1
      from_port   = 0
      to_port     = 0
      protocol    = "-1"
      cidr_blocks = ["0.0.0.0/0"]
      description = "Allow all outbound traffic"
    }
  ]
}



module "nat" {
  source = "../"

  name                        = "example"
  vpc_id                      = module.vpc.vpc_id
  security_group_ids          = [module.security_group.security_group_id] 
  public_subnet               = module.subnets.public_subnet_id[0]
  private_subnets_cidr_blocks = module.subnets.private_subnet_cidrs
  private_route_table_ids     = module.subnets.private_route_tables_id
  network_interface_id        = aws_network_interface.this.id

  # enable port forwarding (optional)
  user_data_write_files = [
    {
      path : "/opt/nat/dnat.sh",
      content : templatefile("./dnat.sh", { ec2_name = "example-terraform-aws-nat-instance" }),
      permissions : "0755",
    },
    {
      path : "/etc/systemd/system/dnat.service",
      content : file("./dnat.service"),
    },
  ]
  user_data_runcmd = [
    ["yum", "install", "-y", "jq"],
    ["systemctl", "enable", "dnat"],
    ["systemctl", "start", "dnat"],
  ]
}

resource "aws_eip" "nat" {
  network_interface = aws_network_interface.this.id
  tags = {
    "Name" = "nat-instance-example"
  }
}

# IAM policy for port forwarding (optional)
resource "aws_iam_role_policy" "dnat_service" {
  role   = module.nat.iam_role_name
  policy = <<EOF
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Effect": "Allow",
            "Action": [
                "ec2:DescribeInstances"
            ],
            "Resource": "*"
        }
    ]
}
EOF
}

# expose http port of the private instance (optional)
# resource "aws_security_group_rule" "dnat_http" {
#   description       = "expose HTTP service"
#   security_group_id = module.nat.sg_id
#   type              = "ingress"
#   protocol          = "tcp"
#   from_port         = 80
#   to_port           = 80
#   cidr_blocks       = ["0.0.0.0/0"]
# }

output "nat_public_ip" {
  value = aws_eip.nat.public_ip
}
