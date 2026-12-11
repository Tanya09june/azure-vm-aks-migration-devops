<#
.SYNOPSIS
    Pre-migration readiness check for Windows Server workloads (AD DS DCs and app VMs).

.DESCRIPTION
    Validates OS version, disk free space, VSS writer health (critical for ASR/Azure Backup),
    pending reboots, W32Time sync, required services, and outbound TCP connectivity to
    DNS and Zabbix. Exits with code 1 if any critical check fails.
#>

[CmdletBinding()]
param(
    [string]$ZabbixServer = "10.10.50.10",
    [string[]]$DnsServers = @("10.10.1.10"),
    [string[]]$RequiredServices = @("W32Time", "WinRM", "Zabbix Agent 2"),
    [int]$MinFreePercent = 15,
    [int]$MaxTimeSkewSeconds = 5
)

$ErrorActionPreference = "Stop"
$script:PassCount = 0
$script:WarnCount = 0
$script:FailCount = 0

function Write-CheckResult {
    param(
        [ValidateSet("PASS", "WARN", "FAIL")]
        [string]$Status,
        [string]$Message
    )
    switch ($Status) {
        "PASS" { $script:PassCount++; Write-Host "[PASS] $Message" -ForegroundColor Green }
        "WARN" { $script:WarnCount++; Write-Host "[WARN] $Message" -ForegroundColor Yellow }
        "FAIL" { $script:FailCount++; Write-Host "[FAIL] $Message" -ForegroundColor Red }
    }
}

$computer = Get-CimInstance -ClassName Win32_ComputerSystem
$os = Get-CimInstance -ClassName Win32_OperatingSystem
Write-Host "=== Windows Pre-Migration Check: $($computer.DNSHostName) ($(Get-Date -Format 'u')) ==="
Write-CheckResult -Status "PASS" -Message "OS: $($os.Caption) (Build $($os.BuildNumber)), DomainRole: $($computer.DomainRole)"

# 1. Fixed Disk Free Space
$volumes = Get-Volume | Where-Object { $_.DriveType -eq 'Fixed' -and $_.DriveLetter }
foreach ($vol in $volumes) {
    if ($vol.Size -gt 0) {
        $freePct = [math]::Round(($vol.SizeRemaining / $vol.Size) * 100, 1)
        $freeGb = [math]::Round($vol.SizeRemaining / 1GB, 1)
        if ($freePct -lt $MinFreePercent) {
            Write-CheckResult -Status "FAIL" -Message "Drive $($vol.DriveLetter): free space ${freePct}% (${freeGb} GB) < ${MinFreePercent}%"
        }
        else {
            Write-CheckResult -Status "PASS" -Message "Drive $($vol.DriveLetter): free space ${freePct}% (${freeGb} GB)"
        }
    }
}

# 2. VSS Writers (unhealthy writers break crash/app-consistent Azure Migrate & Backup snapshots)
try {
    $vssOutput = & vssadmin.exe list writers 2>&1 | Out-String
    $badWriters = [regex]::Matches($vssOutput, "Writer name:\s+'([^']+)'[\s\S]*?State:\s+\[(\d+)\]\s+([^\r\n]+)") |
        Where-Object { $_.Groups[2].Value -ne "1" }
    if ($badWriters.Count -gt 0) {
        foreach ($bw in $badWriters) {
            Write-CheckResult -Status "FAIL" -Message "Unhealthy VSS Writer '$($bw.Groups[1].Value)': [$($bw.Groups[2].Value)] $($bw.Groups[3].Value)"
        }
    }
    else {
        Write-CheckResult -Status "PASS" -Message "All VSS writers are in [1] Stable state."
    }
}
catch {
    Write-CheckResult -Status "WARN" -Message "Unable to query VSS writers (requires elevated Administrator shell): $_"
}

# 3. Pending Reboot Detection
$pendingRebootKeys = @(
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending",
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired"
)
$rebootNeeded = $false
foreach ($key in $pendingRebootKeys) {
    if (Test-Path -Path $key) { $rebootNeeded = $true }
}
if ($rebootNeeded) {
    Write-CheckResult -Status "WARN" -Message "Pending Windows reboot detected; reboot before replication cutover."
}
else {
    Write-CheckResult -Status "PASS" -Message "No pending OS reboot detected."
}

# 4. Required Services (auto-include AD DS services if Domain Controller)
$servicesToCheck = [System.Collections.Generic.List[string]]::new($RequiredServices)
if ($computer.DomainRole -in 4, 5) {
    foreach ($dcSvc in @("NTDS", "DNS", "DFSR", "Netlogon")) {
        if (-not $servicesToCheck.Contains($dcSvc)) { $servicesToCheck.Add($dcSvc) }
    }
}

foreach ($svcName in $servicesToCheck) {
    $svc = Get-Service -Name $svcName -ErrorAction SilentlyContinue
    if ($null -eq $svc) {
        Write-CheckResult -Status "FAIL" -Message "Service '$svcName' is not installed."
    }
    elseif ($svc.Status -ne "Running") {
        Write-CheckResult -Status "FAIL" -Message "Service '$svcName' is $($svc.Status) (expected Running)."
    }
    else {
        Write-CheckResult -Status "PASS" -Message "Service '$svcName' is Running."
    }
}

# 5. W32Time Synchronization Check
try {
    $w32Status = & w32tm.exe /query /status 2>&1 | Out-String
    if ($w32Status -match "Source:\s+(.+)") {
        $source = $Matches[1].Trim()
        if ($source -match "Local CMOS Clock|Free-running") {
            Write-CheckResult -Status "WARN" -Message "W32Time source is '$source'; configure NTP/AD hierarchy sync."
        }
        else {
            Write-CheckResult -Status "PASS" -Message "W32Time syncing from: $source"
        }
    }
    if ($w32Status -match "Last Successful Sync Time:\s+(.+)") {
        Write-CheckResult -Status "PASS" -Message "Last W32Time sync: $($Matches[1].Trim())"
    }
}
catch {
    Write-CheckResult -Status "WARN" -Message "Failed to query W32Time status: $_"
}

# 6. Network Reachability (DNS 53, Zabbix 10051, RDP 3389 local listener)
foreach ($dns in $DnsServers) {
    $res = Test-NetConnection -ComputerName $dns -Port 53 -WarningAction SilentlyContinue
    if ($res.TcpTestSucceeded) {
        Write-CheckResult -Status "PASS" -Message "TCP/53 reachable on DNS server $dns"
    }
    else {
        Write-CheckResult -Status "FAIL" -Message "TCP/53 unreachable on DNS server $dns"
    }
}

$zbxRes = Test-NetConnection -ComputerName $ZabbixServer -Port 10051 -WarningAction SilentlyContinue
if ($zbxRes.TcpTestSucceeded) {
    Write-CheckResult -Status "PASS" -Message "TCP/10051 reachable on Zabbix server $ZabbixServer"
}
else {
    Write-CheckResult -Status "FAIL" -Message "TCP/10051 unreachable on Zabbix server $ZabbixServer"
}

$rdpListener = Get-NetTCPConnection -LocalPort 3389 -State Listen -ErrorAction SilentlyContinue
if ($rdpListener) {
    Write-CheckResult -Status "PASS" -Message "RDP listener active on TCP/3389."
}
else {
    Write-CheckResult -Status "WARN" -Message "RDP is not listening on TCP/3389."
}

Write-Host "=== Summary: PASS=$($script:PassCount) WARN=$($script:WarnCount) FAIL=$($script:FailCount) ==="
if ($script:FailCount -gt 0) {
    exit 1
}
