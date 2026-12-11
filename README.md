# azure-vm-aks-migration-devops

Production-style Infrastructure-as-Code, CI/CD, migration tooling, and monitoring configuration for migrating on-premises Windows and Linux workloads into Azure (Dev/Test/Prod) with a phased modernization path to Azure Kubernetes Service (AKS).

## Architecture Overview

The landing zone uses a spoke VNet topology per environment (`dev`, `test`, `prod`), designed to connect to an enterprise Hub VNet (ExpressRoute/VPN Gateway and optional Azure Firewall) while segregating workloads by role and security boundary:

```text
On-Premises (10.10.0.0/16) ──[ExpressRoute / S2S VPN]──► Hub VNet (Firewall / Bastion / GW)
                                                               │
                                                        [VNet Peering]
                                                               │
                                                               ▼
                                          Spoke VNet: vnet-mig-<env> (10.4x.0.0/16)
                                          ├── snet-mig-<env>-adds       (AD DS DCs, DNS)
                                          ├── snet-mig-<env>-app-linux  (Wave 2 Linux VMs)
                                          ├── snet-mig-<env>-app-win    (Wave 2 Windows/IIS VMs)
                                          ├── snet-mig-<env>-aks-nodes  (Wave 3 AKS System + User Pools)
                                          └── snet-mig-<env>-mgmt       (Jumpboxes / Self-Hosted Agents)
```

- **State & Environment Separation**: Remote state is isolated per environment via `environments/{dev,test,prod}/backend.hcl` using Azure AD storage authentication (`use_azuread_auth = true`) and environment-specific `terraform.tfvars`.
- **Least-Privilege Network & IAM**:
  - Every subnet has an explicit NSG ending with a `DenyAllOtherInbound` rule (priority `4096`). SSH (`22`), RDP (`3389`), and WinRM (`5986`) are restricted to `mgmt_allowed_cidrs` (`0.0.0.0/0` is rejected by variable validation).
  - AKS uses Entra ID RBAC (`local_account_disabled = true`), OIDC + Workload Identity, `Network Contributor` scoped strictly to its node subnet, and `AcrPull` scoped to the container registry.
- **Data Safety & Backup**: Every VM is assigned a `critical` or `standard` backup tier in Recovery Services Vault (`rsv-mig-<env>`) with soft-delete enabled and vault immutability (`Unlocked` in Test, `Locked` + `GeoRedundant` in Prod).

## Repository Layout

```text
.
├── docs/
│   └── runbook-migration-cutover.md     # Wave execution, backup & rollback procedures
├── monitoring/zabbix/
│   ├── monitoring-standards.md          # Host tags, alert thresholds & maintenance rules
│   ├── zabbix_agent2-linux.conf         # Agent 2 PSK config + Linux migration UserParameters
│   └── zabbix_agent2-windows.conf       # Agent 2 PSK config + Windows AD/reboot checks
├── pipelines/
│   ├── azure-pipelines.yml              # Multi-stage validate -> dev -> test -> prod pipeline
│   └── templates/terraform-env.yml      # Reusable OIDC plan/apply + smoke-check stage template
├── scripts/
│   ├── aks-smoke-check.sh               # Post-deploy AKS node, CoreDNS & endpoint verification
│   ├── precheck-linux.sh                # Linux pre-migration disk/fstab/LIS/NTP/port check
│   ├── precheck-windows.ps1             # Windows pre-migration disk/VSS/AD/W32Time check
│   └── sync-and-verify.sh               # Throttled incremental rsync + SHA-256 verification
└── terraform/
    ├── environments/{dev,test,prod}/    # Per-environment backend.hcl and terraform.tfvars
    ├── modules/{aks,backup,compute,network}/
    ├── locals.tf
    ├── main.tf
    ├── outputs.tf
    ├── providers.tf
    └── variables.tf
```

## Quick Start (Local Plan)

> Secrets (`linux_ssh_public_key`, `windows_admin_password`) are never committed to `.tfvars`; in CI they are injected from Azure DevOps Key Vault variable groups as `TF_VAR_*`.

```bash
cd terraform
export TF_VAR_linux_ssh_public_key="$(cat ~/.ssh/id_ed25519.pub)"
export TF_VAR_windows_admin_password="<retrieved-from-key-vault>"

terraform init -reconfigure -backend-config="environments/dev/backend.hcl"
terraform plan -var-file="environments/dev/terraform.tfvars"
```

## CI/CD Pipeline Flow

[`pipelines/azure-pipelines.yml`](pipelines/azure-pipelines.yml) runs on a self-hosted Linux agent pool (`platform-linux-agents`) inside the management network:

1. **Validate**: Runs `terraform fmt -check -recursive`, `terraform validate`, and `tflint` (when present) on PRs and `main`.
2. **Plan (`dev` -> `test` -> `prod`)**: Authenticates via Azure DevOps OIDC Workload Identity Federation (`addSpnToEnvironment: true` + `ARM_OIDC_TOKEN`), generates a binary `.tfplan` and human-readable `-plan.txt`, and publishes them as pipeline artifacts.
3. **Apply & Verify**: On `main`, deployment jobs target Azure DevOps Environments (`infra-dev`, `infra-test`, `infra-prod`), enforcing manual approval gates on `infra-test` and `infra-prod` before applying the exact planned artifact and running `az vm list` + [`scripts/aks-smoke-check.sh`](scripts/aks-smoke-check.sh).

## Design Decisions & Trade-Offs

- **Two-stage VM lift-and-shift before AKS vs. direct rewrite**: Migrating stable Linux/Windows workloads to IaaS first (Waves 1–2) decouples network/DNS/AD cutover risk from container refactoring (Wave 3). Trade-off: temporary IaaS compute overlap cost during the transition window.
- **Hub Firewall UDR excluded from `snet-aks-nodes` by default**: In [`terraform/modules/network/main.tf`](terraform/modules/network/main.tf), the `0.0.0.0/0 -> VirtualAppliance` UDR is attached to `adds`, `app_linux`, `app_win`, and `mgmt`, but not `aks_nodes`. Attaching a forced-tunnel UDR to an AKS subnet using `loadBalancer` outbound type causes asymmetric routing; switching AKS outbound traffic through Azure Firewall requires setting `outbound_type = "userDefinedRouting"` in the `aks` module alongside firewall FQDN rules for MCR/AKS control plane.
- **Vault immutability locked in Prod**: `backup_immutability_state = "Locked"` protects against ransomware and accidental deletion, at the cost of preventing early vault or backup policy destruction via `terraform destroy`.
- **Fresh DC promotion over VM image migration**: AD DS Domain Controllers are deployed clean via Terraform (`caching = "None"` on the NTDS disk, automatic OS reboots disabled) and joined as replica DCs rather than lifting VMware/Hyper-V snapshots, avoiding USN rollback risks.
