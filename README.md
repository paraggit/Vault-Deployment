# HashiCorp Vault on IBM Cloud (Terraform)

This repository deploys a **minimal, single-node** [HashiCorp Vault](https://www.vaultproject.io/) (Community Edition) on **IBM Cloud VPC** for **testing and development** only. It provisions a Virtual Server Instance (VSI) with Ubuntu 22.04, a public floating IP, and first-boot configuration via **cloud-init**.

This setup is **not** intended for production: there is no high availability, no auto-unseal, no external DNS, and TLS uses a **self-signed** certificate generated on the VM.

## What gets created

| Area | Resources |
|------|-----------|
| Network | VPC, subnet with a public gateway (required for a floating IP), security group |
| Security group (inbound) | TCP **22** (SSH), TCP **8200** (Vault API and UI) |
| Compute | One VSI (default profile `bx2-2x8`: 2 vCPU, 8 GiB RAM in typical regions), Ubuntu 22.04 minimal |
| IP | Floating IP attached to the instance primary network interface |
| Identity | Existing IBM Cloud VPC **SSH key** (by name); Terraform does not upload keys |

Vault is installed and started by **cloud-init**: Raft storage under `/opt/vault/data`, listener on `0.0.0.0:8200` with TLS, UI enabled, **systemd** unit with `Restart=on-failure`, and a static hostname (`vault_domain`, default `odf-qe-vault1`) in `/etc/hosts` on the VM.

## Prerequisites

- [Terraform](https://developer.hashicorp.com/terraform/install) **>= 1.0**
- An [IBM Cloud](https://cloud.ibm.com/) account and API key
- A **VPC SSH key** already [added in IBM Cloud](https://cloud.ibm.com/docs/vpc?topic=vpc-ssh-keys) for your region (the **public** key). Your **private** key on your machine must match that key (this project defaults the local path to `~/.ssh/openshift-dev.pem` for convenience in outputs and documentation).
- Optional: [IBM Cloud CLI](https://cloud.ibm.com/docs/cli?topic=cli-install-ibmcloud-cli) (`ibmcloud`) to list images or verify resources

## Project layout

| File | Purpose |
|------|---------|
| `main.tf` | Provider, VPC, subnet, public gateway, security group, VSI, floating IP, cloud-init wiring |
| `variables.tf` | Input variables |
| `outputs.tf` | Floating IP, SSH command, Vault URL, IDs |
| `cloud-init.yaml` | Cloud-init template (rendered by Terraform `templatefile` with Vault version, domain, paths) |
| `terraform.tfvars.example` | Example variable values (copy to `terraform.tfvars`) |

Do **not** commit `terraform.tfvars`, API keys, or private keys. `.gitignore` excludes common sensitive and state files.

## Authentication

The IBM provider reads the API key from the environment:

```bash
export IC_API_KEY="<your-ibm-cloud-api-key>"
```

Do not put API keys in tracked files. You can also use `TF_VAR_*` only if you introduce variables for secrets (this project does not require that for the API key).

## Configure variables

1. Copy the example file:

   ```bash
   cp terraform.tfvars.example terraform.tfvars
   ```

2. Edit `terraform.tfvars` and set at least:

   - `region`, `zone` (zone must belong to the region, e.g. `us-south` / `us-south-1`)
   - `vpc_name`, `instance_name`
   - `ssh_key_name` — the **exact name** of an **existing** VPC SSH key in IBM Cloud for that region (not the `.pem` filename on disk). List keys:

     ```bash
     ibmcloud is keys
     ```

     If you have no key yet, create one in the [console (VPC → SSH keys)](https://cloud.ibm.com/vpc-ext/network/sshKeys) or upload via `ibmcloud is key-create`.

3. Optional: `ssh_private_key_path` (default `~/.ssh/openshift-dev.pem`) — used only for the **`ssh_connect_command`** output and your own SSH usage; IBM Cloud still uses `ssh_key_name` for instance access.

4. **Ubuntu image:** Leave `ubuntu_image_name` empty (`""`) in `terraform.tfvars` to let Terraform pick a public **Ubuntu 22.04 minimal amd64** image in your region. If you need a specific build, set `ubuntu_image_name` to the exact name from:

   ```bash
   ibmcloud is images --visibility public | grep ubuntu-22-04
   ```

   Use the row whose name contains **`minimal-amd64`** for normal **x86** profiles (`bx2-*`). Rows with **`minimal-s390x`** are for a different CPU architecture—do not use those unless you intentionally deploy on s390x.

   After apply, check `terraform output ubuntu_image_name_selected` to see which image was used.

## Deploy

```bash
terraform init
terraform plan -out=tfplan
terraform apply tfplan
```

To destroy everything managed by this configuration:

```bash
terraform destroy
```

## Outputs

After apply, useful outputs include:

| Output | Meaning |
|--------|---------|
| `floating_ip_address` | Public IP to attach to your hostname in `/etc/hosts` |
| `ssh_connect_command` | Full `ssh` command using `ssh_private_key_path` and the `ubuntu` user |
| `vault_domain` | Hostname used in Vault and on the VM (`/etc/hosts`) |
| `vault_url` | Example URL `https://<vault_domain>:8200` (works once hosts are set) |
| `ubuntu_image_name_selected` | Public image name used for the VSI (useful when `ubuntu_image_name` is left blank) |
| `instance_id`, `vpc_id` | IBM resource IDs |

Example:

```bash
terraform output -raw ssh_connect_command
terraform output -raw floating_ip_address
```

## Client hostname (no public DNS)

Vault is configured with `api_addr` like `https://odf-qe-vault1:8200` (default `vault_domain`). There is **no** DNS record in this design. On **every client** that should use that name (your laptop, CI runner, etc.), add a line to `/etc/hosts` (Linux/macOS) or the Windows hosts file, using the **floating IP** from Terraform output:

```text
<FLOATING_IP>  odf-qe-vault1
```

If you change `vault_domain`, use that name instead of `odf-qe-vault1`.

The VM also maps `127.0.0.1` to the same hostname in `/etc/hosts` so local processes on the server resolve the name consistently.

## SSH access

Default SSH user on the IBM Ubuntu image is **`ubuntu`**.

```bash
ssh -i ~/.ssh/openshift-dev.pem ubuntu@<FLOATING_IP>
```

Ensure the private key permissions are restrictive (`chmod 600 ~/.ssh/openshift-dev.pem`). The key must match the public key registered under `ssh_key_name` in IBM Cloud.

## Vault: initialize and unseal

1. SSH to the instance (or run Vault CLI from a machine that has `/etc/hosts` set and can reach port 8200).

2. **First-time only:** install the Vault CLI on your client if needed, or use the binary installed on the server (`/usr/local/bin/vault`).

3. Point the CLI at Vault using the **hostname** (not only the raw IP), matching the certificate and `api_addr`:

   ```bash
   export VAULT_ADDR='https://odf-qe-vault1:8200'
   export VAULT_SKIP_VERIFY=true
   ```

   `VAULT_SKIP_VERIFY=true` is appropriate for this **test** self-signed certificate. For production you would use a proper CA and trust store.

4. **Initialize** (once per fresh data directory; saves unseal keys and root token — store them securely):

   ```bash
   vault operator init -key-shares=1 -key-threshold=1
   ```

5. **Unseal** with the key printed by `init`:

   ```bash
   vault operator unseal
   ```

6. Sign in with the **Initial Root Token** from `init` for administration, or open the **Vault UI** in a browser at `https://odf-qe-vault1:8200` (with the same `/etc/hosts` mapping and accepting the browser warning for self-signed TLS).

## TLS and certificates

On first boot, cloud-init generates a **self-signed** certificate and key with OpenSSL under `/etc/vault.d/` (for example `tls.crt` and `tls.key`) and points the Vault listener at those files. The subject/SAN include the configured `vault_domain`. This is suitable for lab use only.

## Variables reference

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `region` | yes | — | IBM Cloud region |
| `zone` | yes | — | Zone within the region |
| `resource_group_name` | no | `Default` | Resource group name |
| `ssh_key_name` | yes | — | Name of existing VPC SSH key in the region |
| `ssh_private_key_path` | no | `~/.ssh/openshift-dev.pem` | Local private key path (outputs / your SSH only) |
| `instance_name` | yes | — | Base name for the VSI and related resources |
| `vpc_name` | yes | — | VPC name |
| `instance_profile` | no | `bx2-2x8` | VSI profile (must exist in region; `ibmcloud is instance-profiles`) |
| `ubuntu_image_name` | no | `""` (auto-select) | Exact public image name, or empty string to auto-select a matching Ubuntu 22.04 minimal amd64 image in the region |
| `subnet_ipv4_address_count` | no | `256` | Subnet IPv4 pool size |
| `vault_version` | no | `1.15.6` | Vault version to download |
| `vault_domain` | no | `odf-qe-vault1` | Hostname for Vault and `/etc/hosts` |
| `vault_raft_data_path` | no | `/opt/vault/data` | Raft data directory on the VM |
| `vault_self_signed_cert_ttl_days` | no | `3650` | Self-signed cert validity (days) |
| `resource_tags` | no | `[]` | Tags on supported resources |

## Terraform and IBM provider

- **Terraform:** `>= 1.0`
- **Provider:** [`IBM-Cloud/ibm`](https://registry.terraform.io/providers/IBM-Cloud/ibm/latest/docs) `~> 1.65`

## Limitations and safety

- **Testing only:** single node, no HA, no auto-unseal, no external DNS.
- **Security group** allows SSH and Vault from `0.0.0.0/0` by default; tighten `remote` for real environments.
- **Secrets:** protect `terraform.tfstate` (it may contain sensitive metadata); use remote state with locking for team use.
- **Vault root token and unseal keys:** treat them like production secrets if you store real data.

## Troubleshooting

- **`No SSH Key found with name …`:** `ssh_key_name` must match a key that already exists in IBM Cloud for that region. Run `ibmcloud is keys` and set `ssh_key_name` to the **Name** column (the example `my-ibm-vpc-ssh-key` is only a placeholder unless you created a key with that name).
- **`instance profile ID does not exist`:** The profile name is region-specific and changes over time. Run `ibmcloud is instance-profiles` and set `instance_profile` to a listed **Name** (this project defaults to `bx2-2x8`; `bx2-1x2` is often unavailable).
- **`No image found` / no Ubuntu image:** Set `ubuntu_image_name` to an exact name from `ibmcloud is images --visibility public --owner ibm | grep ubuntu-22-04`, or leave `ubuntu_image_name` empty for auto-selection. Ensure `ibmcloud target -r <region>` matches your Terraform `region`.
- **SSH permission denied:** Confirm `ssh_key_name` matches the uploaded key and your local private key is the correct pair.
- **Vault unreachable from browser:** Confirm `/etc/hosts` on the client, firewall, and that cloud-init finished (`cloud-init status` on the VM).
- **TLS errors in CLI:** Use `VAULT_SKIP_VERIFY=true` for this lab setup or import the server cert into your trust store.

## References

- [HashiCorp Vault documentation](https://developer.hashicorp.com/vault/docs)
- [IBM Cloud VPC Terraform provider](https://registry.terraform.io/providers/IBM-Cloud/ibm/latest/docs)
- [IBM Cloud VPC overview](https://cloud.ibm.com/docs/vpc)
