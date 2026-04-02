# =============================================================================
# Input variables — avoid hardcoding; use terraform.tfvars for environment values.
# =============================================================================

variable "region" {
  type        = string
  description = "IBM Cloud region (e.g. us-south, eu-gb)."
}

variable "zone" {
  type        = string
  description = "IBM Cloud zone within the region (e.g. us-south-1)."
}

variable "resource_group_name" {
  type        = string
  description = "Existing resource group name for all resources."
  default     = "Default"
}

variable "ssh_key_name" {
  type        = string
  description = "Exact name of an existing VPC SSH key in this region (IBM Cloud → VPC → SSH keys). Must match: ibmcloud is keys. Not the .pem filename — the key’s display name in IBM."
}

variable "ssh_private_key_path" {
  type        = string
  description = "Path to the local SSH *private* key used to connect to the VSI (IBM Terraform only registers the public key in the cloud; this path is for your ssh command and outputs)."
  default     = "~/.ssh/openshift-dev.pem"
}

variable "instance_name" {
  type        = string
  description = "Base name for the VSI and related resources."
}

variable "vpc_name" {
  type        = string
  description = "Name of the VPC."
}

variable "instance_profile" {
  type        = string
  description = "VSI profile name in this region (e.g. bx2-2x8). IBM often has no bx2-1x2; list: ibmcloud is instance-profiles | grep -E '^bx2-'"
  default     = "bx2-2x8"
}

variable "ubuntu_image_name" {
  type        = string
  description = "Exact public image name for Ubuntu 22.04 minimal amd64 in this region. Leave empty (\"\") to auto-pick the lexicographically last match for pattern ibm-ubuntu-22-04-*-minimal-amd64-* (override if the wrong image is chosen). List: ibmcloud is images --visibility public --owner ibm | grep ubuntu-22-04"
  default     = ""
}

variable "subnet_ipv4_address_count" {
  type        = number
  description = "Number of IPv4 addresses for the subnet (IBM API uses power-of-two sized pools; 256 is typical)."
  default     = 256
}

variable "vault_version" {
  type        = string
  description = "HashiCorp Vault version to install (e.g. 1.15.6). See https://releases.hashicorp.com/vault/"
  default     = "1.15.6"
}

variable "vault_domain" {
  type        = string
  description = "Hostname used in api_addr/cluster_addr and TLS CN/SAN (no external DNS; use client /etc/hosts)."
  default     = "odf-qe-vault1"
}

variable "vault_raft_data_path" {
  type        = string
  description = "Local Raft storage directory on the VM."
  default     = "/opt/vault/data"
}

variable "vault_self_signed_cert_ttl_days" {
  type        = number
  description = "Validity period in days for the self-signed TLS certificate generated on first boot."
  default     = 3650
}

variable "resource_tags" {
  type        = list(string)
  description = "Optional list of tags applied to supported resources."
  default     = []
}
