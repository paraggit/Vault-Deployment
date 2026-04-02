# =============================================================================
# HashiCorp Vault on IBM Cloud VPC — minimal test deployment
# =============================================================================
#
# --- Run Terraform ---
#   1. Install Terraform >= 1.0 and IBM Cloud CLI (optional, for verification).
#   2. Export IBM Cloud API key:
#        export IC_API_KEY="<your-api-key>"
#   3. Copy and edit variables:
#        cp terraform.tfvars.example terraform.tfvars
#   4. Initialize and apply:
#        terraform init
#        terraform plan -out=tfplan
#        terraform apply tfplan
#
# --- Client /etc/hosts (your laptop or bastion) ---
#   After apply, note `floating_ip_address` from outputs. Add:
#        <FLOATING_IP>  odf-qe-vault1
#   Then reach the UI/API at: https://odf-qe-vault1:8200
#   (Self-signed TLS: use -tls-skip-verify with the CLI or trust the cert.)
#
# --- Initialize and unseal Vault (first time on the VM) ---
#   SSH (private key path defaults to ~/.ssh/openshift-dev.pem; override via var ssh_private_key_path):
#        ssh -i ~/.ssh/openshift-dev.pem ubuntu@<FLOATING_IP>
#   Or use output: terraform output -raw ssh_connect_command
#
#   Export for TLS (self-signed; skip verify for testing):
#        export VAULT_ADDR='https://odf-qe-vault1:8200'
#        export VAULT_SKIP_VERIFY=true
#
#   Initialize (run once, saves recovery keys and root token):
#        vault operator init -key-shares=1 -key-threshold=1
#
#   Unseal (use the Unseal Key from init output):
#        vault operator unseal
#
#   Log in with the Initial Root Token for administration.
#
# =============================================================================

terraform {
  required_version = ">= 1.0"

  required_providers {
    ibm = {
      source  = "IBM-Cloud/ibm"
      version = "~> 1.65"
    }
  }
}

# -----------------------------------------------------------------------------
# Provider: region must match your VPC zone (e.g. zone us-south-1 → region us-south).
# -----------------------------------------------------------------------------
# API key: set IC_API_KEY in the environment (do not commit keys).
provider "ibm" {
  region = var.region
}

# -----------------------------------------------------------------------------
# Data sources: existing SSH key and resource group
# -----------------------------------------------------------------------------
data "ibm_is_ssh_key" "existing" {
  name = var.ssh_key_name
}

data "ibm_resource_group" "group" {
  name = var.resource_group_name
}

# -----------------------------------------------------------------------------
# Ubuntu 22.04 minimal image (public). Lists images for the provider region; either
# use an exact name (var.ubuntu_image_name) or auto-select a matching minimal amd64 image.
# -----------------------------------------------------------------------------
data "ibm_is_images" "public" {
  visibility = "public"
  status     = "available"
}

locals {
  ubuntu_image_regex = "^ibm-ubuntu-22-04-[0-9]+-minimal-amd64-[0-9]+$"
  ubuntu_candidates = trimspace(var.ubuntu_image_name) != "" ? [
    for img in data.ibm_is_images.public.images : img if img.name == var.ubuntu_image_name
    ] : [
    for img in data.ibm_is_images.public.images : img if can(regex(local.ubuntu_image_regex, img.name))
  ]
  ubuntu_sorted_names = sort(local.ubuntu_candidates[*].name)
  ubuntu_chosen_name = length(local.ubuntu_sorted_names) > 0 ? local.ubuntu_sorted_names[length(local.ubuntu_sorted_names) - 1] : null
  ubuntu_image_id = local.ubuntu_chosen_name != null ? one([for img in local.ubuntu_candidates : img.id if img.name == local.ubuntu_chosen_name]) : null
}

# -----------------------------------------------------------------------------
# VPC core networking: public gateway so the subnet can use a floating IP
# -----------------------------------------------------------------------------
resource "ibm_is_vpc" "vault" {
  name                      = var.vpc_name
  resource_group            = data.ibm_resource_group.group.id
  address_prefix_management = "auto"
  tags                      = var.resource_tags
}

resource "ibm_is_public_gateway" "vault" {
  name           = "${var.instance_name}-pgw"
  vpc            = ibm_is_vpc.vault.id
  zone           = var.zone
  resource_group = data.ibm_resource_group.group.id
  tags           = var.resource_tags
}

resource "ibm_is_subnet" "vault" {
  name                     = "${var.instance_name}-subnet"
  vpc                      = ibm_is_vpc.vault.id
  zone                     = var.zone
  total_ipv4_address_count = var.subnet_ipv4_address_count
  public_gateway           = ibm_is_public_gateway.vault.id
  resource_group           = data.ibm_resource_group.group.id
  tags                     = var.resource_tags
}

# -----------------------------------------------------------------------------
# Security group: SSH + Vault UI/API (8200) from any source (narrow for production)
# -----------------------------------------------------------------------------
resource "ibm_is_security_group" "vault" {
  name           = "${var.instance_name}-sg"
  vpc            = ibm_is_vpc.vault.id
  resource_group = data.ibm_resource_group.group.id
  tags           = var.resource_tags
}

resource "ibm_is_security_group_rule" "allow_ssh" {
  group     = ibm_is_security_group.vault.id
  direction = "inbound"
  remote    = "0.0.0.0/0"
  tcp {
    port_min = 22
    port_max = 22
  }
}

resource "ibm_is_security_group_rule" "allow_vault" {
  group     = ibm_is_security_group.vault.id
  direction = "inbound"
  remote    = "0.0.0.0/0"
  tcp {
    port_min = 8200
    port_max = 8200
  }
}

# Allow all outbound (default reply traffic; explicit outbound is permissive for package installs)
resource "ibm_is_security_group_rule" "allow_all_outbound" {
  group     = ibm_is_security_group.vault.id
  direction = "outbound"
  remote    = "0.0.0.0/0"
}

# -----------------------------------------------------------------------------
# Cloud-init: Vault install, TLS, systemd (see cloud-init.yaml)
# -----------------------------------------------------------------------------
locals {
  user_data = templatefile("${path.module}/cloud-init.yaml", {
    vault_version              = var.vault_version
    vault_domain               = var.vault_domain
    vault_raft_path            = var.vault_raft_data_path
    vault_tls_cert_path        = "/etc/vault.d/tls.crt"
    vault_tls_key_path         = "/etc/vault.d/tls.key"
    vault_self_signed_cert_ttl = var.vault_self_signed_cert_ttl_days
  })
}

# -----------------------------------------------------------------------------
# Virtual Server Instance (Ubuntu 22.04; profile from var.instance_profile, default bx2-2x8) with floating IP
# -----------------------------------------------------------------------------
resource "ibm_is_instance" "vault" {
  name           = var.instance_name
  vpc            = ibm_is_vpc.vault.id
  zone           = var.zone
  image          = local.ubuntu_image_id
  profile        = var.instance_profile
  keys           = [data.ibm_is_ssh_key.existing.id]
  resource_group = data.ibm_resource_group.group.id
  tags           = var.resource_tags

  primary_network_interface {
    subnet          = ibm_is_subnet.vault.id
    security_groups = [ibm_is_security_group.vault.id]
  }

  user_data = local.user_data

  lifecycle {
    precondition {
      condition     = local.ubuntu_image_id != null
      error_message = "No Ubuntu 22.04 minimal amd64 image found in this region. Set ubuntu_image_name in terraform.tfvars to an exact name from: ibmcloud is images --visibility public --owner ibm | grep ubuntu-22-04"
    }
  }
}

resource "ibm_is_floating_ip" "vault" {
  name           = "${var.instance_name}-fip"
  target         = ibm_is_instance.vault.primary_network_interface[0].id
  resource_group = data.ibm_resource_group.group.id
  tags           = var.resource_tags
}
