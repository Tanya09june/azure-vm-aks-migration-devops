# Zabbix Monitoring Standards & Alerting Thresholds

All VMs provisioned by Terraform and migrated from on-premises must register in Zabbix with standardized host tags matching the Azure resource tags so alert routing, maintenance suppression, and ownership stay consistent across migration waves.

## 1. Mandatory Host Tags

| Tag Key | Allowed Values / Example | Purpose |
| --- | --- | --- |
| `env` | `dev`, `test`, `prod` | Routes alerts to non-prod Slack vs prod PagerDuty/on-call |
| `os` | `linux`, `windows` | Assigns OS template (`Linux by Zabbix agent active` / `Windows by Zabbix agent active`) |
| `role` | `adds-dc`, `api-backend`, `legacy-iis-app`, `aks-node` | Applies role-specific service monitors and runbook links |
| `migration_wave` | `wave-1-core-infra`, `wave-2-linux-apps`, `wave-2-windows-apps` | Enables wave-level maintenance windows during cutover |

## 2. Alert & Trigger Guidelines

| Category | Metric / Item Key | Warning Threshold | High / Critical Threshold | Notes |
| --- | --- | --- | --- | --- |
| **Agent Reachability** | `zabbix[host,agent,available]` / `agent.ping` | `nodata(3m)=1` (non-prod) | `nodata(5m)=1` (prod) | Suppress during scheduled cutover maintenance window |
| **CPU Utilization** | `system.cpu.util[,idle]` (`100 - idle`) | `avg(10m) > 85%` | `avg(15m) > 95%` | Pair with `system.cpu.load[all,avg5] > {$VCPU_COUNT} * 1.5` on Linux |
| **Memory Available** | `vm.memory.size[pavailable]` | `avg(10m) < 15%` | `avg(10m) < 8%` | Check swap thrashing (`system.swap.size[,pfree] < 50%`) |
| **Disk Space** | `vfs.fs.size[{#FSNAME},pfree]` | `< 20%` free | `< 10%` free (or `< 5 GB` on OS disk) | Critical on `C:\` / `/` and NTDS (`E:\`) volumes |
| **Disk Inodes (Linux)** | `vfs.fs.inode[{#FSNAME},pfree]` | `< 15%` free | `< 5%` free | Prevents silent write failures on log/upload volumes |
| **Time Drift** | `mig.chrony.offset` / `mig.w32time.offset` | `abs(offset) > 1.0s` | `abs(offset) > 5.0s` | Kerberos/AD authentication fails above 300s skew |
| **Core Linux Services** | `systemd.unit.info[{#UNIT},ActiveState]` | N/A | `<> "active"` for 2m | Mandatory: `sshd`, `chronyd`, `zabbix-agent2`, app units (`nginx`, `api`) |
| **Core Windows Services** | `service.info[{#SERVICE},state]` | N/A | `<> 0` (Running) for 2m | Mandatory on DCs: `NTDS`, `DNS`, `DFSR`, `Netlogon`, `W32Time`; on IIS: `W3SVC` |

## 3. Cutover Maintenance & Noise Control

1. Before starting Azure Migrate failover or `sync-and-verify.sh` final cutover for a wave, create a Zabbix maintenance window scoped by tag `migration_wave = <wave-name>` (with data collection enabled).
2. Immediately after cutover, verify `agent.ping` and active checks (`10051`) from the new Azure private IP; update host interface IP if the VM changed IP space during re-IPing.
3. Confirm AD DC hosts (`role = adds-dc`) show zero `NTDS`/`DFSR` replication errors before removing the maintenance suppression.
