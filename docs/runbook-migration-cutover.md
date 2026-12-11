# Cloud Migration & Cutover Runbook

This runbook covers the operational sequence for migrating on-premises Windows (AD DS, IIS) and Linux workloads into Azure Dev/Test/Prod landing zones, verifying data safety, and executing wave-based cutovers.

---

## 1. Pre-Cutover Checklist (T-48 Hours to T-2 Hours)

1. **Lower DNS TTLs**: Reduce TTL on migrated service records (`A`/`CNAME`) from `3600s` to `60s` at least 48 hours before cutover.
2. **Infrastructure & State**:
   - Confirm the target environment (`dev`, `test`, or `prod`) Terraform pipeline run succeeded with zero drift.
   - Verify VNet peering, ExpressRoute/VPN BGP routes, and NSG rules allow traffic between on-premises (`10.10.0.0/16`) and the target spoke VNet.
3. **Host Readiness Checks**:
   - Linux hosts: run [`scripts/precheck-linux.sh`](../scripts/precheck-linux.sh) and resolve any `[FAIL]` items (especially `/etc/fstab` `/dev/sd*` references, missing `hv_vmbus`/`hv_storvsc`, or `<10%` disk headroom).
   - Windows hosts: run [`scripts/precheck-windows.ps1`](../scripts/precheck-windows.ps1) in an elevated PowerShell session and verify all VSS writers report `[1] Stable` and no pending reboot blocks snapshot consistency.
4. **Backup Baseline**:
   - Confirm Recovery Services Vault (`rsv-mig-<env>`) policies (`pol-mig-<env>-vm-critical` / `standard`) are attached and initial restore points exist for already-provisioned Azure VMs.
5. **Monitoring Maintenance Window**:
   - Create a Zabbix maintenance window filtered by tag `migration_wave=<wave>` so cutover reboots do not trigger false-positive pages.

---

## 2. Migration Waves

### Wave 1 — Core Infrastructure (AD DS, DNS, Management)
*Target hosts: `dc-prod-01`, `dc-prod-02` in `snet-mig-<env>-adds`.*

1. **Do not lift-and-shift Domain Controllers by VM snapshot.** Provision fresh Windows Server VMs via Terraform (`role = "adds-dc"`), attach the dedicated `ntds` data disk (`caching = "None"`), and promote them as replica Domain Controllers via `Install-ADDSDomainController`.
2. Add the new Azure subnet (`10.42.1.0/24`) to Active Directory Sites and Services (`Azure-WestEurope`) and link it to the site link with appropriate replication interval.
3. Verify AD replication and SYSVOL health before moving workloads:
   ```powershell
   dcdiag /v /c /d /e
   repadmin /replsummary
   repadmin /showrepl * /csv
   ```
4. Confirm `custom_dns_servers` on the Azure VNet points to the Azure DCs (`10.42.1.10`, `10.42.1.11`) so Wave 2 VMs resolve internal zones locally without traversing the WAN for every query.

### Wave 2 — Linux & Windows Application VMs (Lift-and-Shift + Incremental Sync)
*Target hosts: `app-api-01/02` (`snet-mig-<env>-app-linux`), `erp-iis-01` (`snet-mig-<env>-app-win`).*

1. Perform initial seed replication (Azure Migrate / ASR for full-image workloads, or [`scripts/sync-and-verify.sh`](../scripts/sync-and-verify.sh) for Linux data volumes):
   ```bash
   ./scripts/sync-and-verify.sh \
     --source /srv/appdata \
     --target azops@10.42.2.10:/srv/appdata \
     --bwlimit 25000
   ```
2. **Cutover Window (App Freeze)**:
   - Place application services in maintenance / read-only mode on-premises and stop batch writers.
   - Run final delta sync with `--mirror` (if deletions must propagate) and allow the SHA-256 verification pass to complete:
     ```bash
     ./scripts/sync-and-verify.sh \
       --source /srv/appdata \
       --target azops@10.42.2.10:/srv/appdata \
       --mirror
     ```
   - Trigger an on-demand Azure Backup snapshot on the target VM before opening live traffic.
   - Start services on the Azure VM, validate local health endpoints, and update DNS records to the Azure private IP.
   - Keep on-premises VMs powered **off** (do not delete) for a 14-day soak period.

### Wave 3 — AKS Modernization Cutover
*Target cluster: `aks-mig-<env>` in `snet-mig-<env>-aks-nodes`.*

1. Deploy containerized workloads onto the `workloads` user node pool (with Workload Identity federated against `aks_oidc_issuer_url` and images pulled via `AcrPull`).
2. Run [`scripts/aks-smoke-check.sh`](../scripts/aks-smoke-check.sh) to verify node readiness, CoreDNS, `managed-csi`, and ingress probe health:
   ```bash
   ./scripts/aks-smoke-check.sh \
     --resource-group rg-mig-prod-aks \
     --cluster-name aks-mig-prod \
     --probe-url https://api.internal.example.com/healthz
   ```
3. Shift traffic incrementally (weighted DNS or Application Gateway / Ingress backend weights: 10% -> 50% -> 100%) while monitoring latency and Zabbix/Container logs.

---

## 3. Rollback Procedures

| Failure Scenario | Rollback Action | Notes / Constraints |
| --- | --- | --- |
| **Wave 2 App VM fails post-cutover** | 1. Stop services on Azure VM.<br>2. Repoint DNS back to on-prem IP (60s TTL).<br>3. If writes occurred in Azure, run reverse `sync-and-verify.sh` before starting on-prem service.<br>4. Power on on-prem VM. | Only valid before significant split-brain writes occur; verify DB transaction logs if database-backed. |
| **OS/Patch corruption on migrated Azure VM** | Restore OS/Data disk from Recovery Services Vault (`rsv-mig-<env>`) using the pre-cutover on-demand recovery point (`Restore Disks` -> swap OS disk or replace VM). | Vault immutability (`Locked` in prod) guarantees recovery points cannot be tampered with or deleted early. |
| **Wave 1 AD DS DC issue** | **NEVER restore an AD DC from a VM disk snapshot** (risks USN rollback). Demote the faulty DC gracefully (or metadata cleanup via `ntdsutil` if unreachable) and promote a fresh Terraform VM. | On-prem DCs remain authoritative until decommissioned after soak period. |
| **Wave 3 AKS deployment regression** | Revert Ingress/DNS weight to Wave 2 Linux VMs (`10.42.2.10-11`) or run `kubectl rollout undo deployment/<name>`. | Keep Wave 2 VMs warm (scaled down or standby) until 7 days of clean AKS operation. |

---

## 4. Post-Cutover Sign-Off

- [ ] All migrated hosts reporting `agent.ping` and active checks in Zabbix with tags `env`, `os`, `role`, `migration_wave`.
- [ ] First scheduled nightly Azure Backup job completed (`Completed` status in `rsv-mig-<env>`).
- [ ] On-premises source VMs disabled/powered off cleanly to avoid IP/DNS or AD SPN conflicts.
- [ ] Maintenance window removed in Zabbix and DNS TTL restored to `3600s`.
