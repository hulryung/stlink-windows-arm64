#Requires -Version 5.1
<#
.SYNOPSIS
    Installs (or removes) a scheduled task that runs Bind-StLink.ps1 whenever Windows
    configures a new device, so a probe that has never been plugged in before is bound
    without any manual step.

.DESCRIPTION
    The scripts are copied to %ProgramFiles%\stlink-arm64-bind so the task does not
    depend on this folder. The task runs as SYSTEM and is triggered by Kernel-PnP
    event 400 ("device was configured"), which Windows logs once per new device
    instance. Bind-StLink.ps1 exits immediately when no ST-LINK needs binding.

.PARAMETER Remove
    Delete the task and the installed copy of the scripts. Existing bindings stay.
#>
[CmdletBinding()]
param([switch]$Remove)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')
Assert-Admin

$taskName = 'ST-LINK ARM64 auto-bind'
$dest = Join-Path $env:ProgramFiles 'stlink-arm64-bind'

if (Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue) {
    Unregister-ScheduledTask -TaskName $taskName -Confirm:$false
}
if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }
if ($Remove) { Write-Host 'Auto-bind task removed.'; exit 0 }

Assert-Arm64
New-Item -ItemType Directory -Path $dest | Out-Null
Copy-Item (Join-Path $PSScriptRoot 'Bind-StLink.ps1'), (Join-Path $PSScriptRoot 'Common.ps1') $dest

$query = "<QueryList><Query Id='0' Path='Microsoft-Windows-Kernel-PnP/Configuration'>" +
         "<Select Path='Microsoft-Windows-Kernel-PnP/Configuration'>" +
         "*[System[Provider[@Name='Microsoft-Windows-Kernel-PnP'] and EventID=400]]</Select></Query></QueryList>"
$script = Join-Path $dest 'Bind-StLink.ps1'
$log = Join-Path $dest 'last-run.log'
# cmd wrapper so the last run's output is kept for troubleshooting
$cmdArgs = "/c powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$script`" -Quiet > `"$log`" 2>&1"

$xml = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Description>Binds newly connected ST-LINK probes to the inbox WinUSB driver (unofficial ARM64 workaround).</Description>
  </RegistrationInfo>
  <Triggers>
    <EventTrigger>
      <Enabled>true</Enabled>
      <Delay>PT2S</Delay>
      <Subscription>$([Security.SecurityElement]::Escape($query))</Subscription>
    </EventTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>S-1-5-18</UserId>
      <RunLevel>HighestAvailable</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>Queue</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <ExecutionTimeLimit>PT5M</ExecutionTimeLimit>
    <Enabled>true</Enabled>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>cmd.exe</Command>
      <Arguments>$([Security.SecurityElement]::Escape($cmdArgs))</Arguments>
    </Exec>
  </Actions>
</Task>
"@

Register-ScheduledTask -TaskName $taskName -Xml $xml | Out-Null
Write-Host "Auto-bind task registered. Scripts installed to $dest"
