output "eni_id" {
  description = "ID of the ENI for the NAT instance"
  value       = aws_network_interface.this.id
}

output "eni_private_ip" {
  description = "Private IP of the ENI for the NAT instance"
  # workaround of https://github.com/terraform-providers/terraform-provider-aws/issues/7522
  value = tolist(aws_network_interface.this.private_ips)[0]
}

output "sg_id" {
  description = "ID of the security group of the NAT instance"
  value       = module.security_group.security_group_id
}
