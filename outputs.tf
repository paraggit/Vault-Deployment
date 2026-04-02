# =============================================================================
# Outputs — values needed for SSH, /etc/hosts, and Vault CLI.
# =============================================================================

output "floating_ip_address" {
  description = "Public floating IP for the Vault VM. Add to client /etc/hosts as: <this> <vault_domain>."
  value       = ibm_is_floating_ip.vault.address
}

output "ssh_connect_command" {
  description = "Ready-to-run SSH to the Ubuntu VSI using ssh_private_key_path (default ~/.ssh/openshift-dev.pem)."
  value       = "ssh -i ${pathexpand(var.ssh_private_key_path)} ubuntu@${ibm_is_floating_ip.vault.address}"
}

output "vault_domain" {
  description = "Hostname configured in Vault api_addr and VM /etc/hosts (map this name to the floating IP on clients)."
  value       = var.vault_domain
}

output "vault_url" {
  description = "Vault UI/API URL using the custom hostname (after client /etc/hosts is updated)."
  value       = "https://${var.vault_domain}:8200"
}

output "instance_id" {
  description = "IBM Cloud VSI ID."
  value       = ibm_is_instance.vault.id
}

output "vpc_id" {
  description = "VPC ID."
  value       = ibm_is_vpc.vault.id
}

output "ubuntu_image_name_selected" {
  description = "Public image name used for the VSI (auto-selected or from ubuntu_image_name)."
  value       = local.ubuntu_chosen_name
}
