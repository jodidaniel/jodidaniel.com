# Registers (or updates) the Windows scheduled task that runs run.sh in WSL
# every Monday at 10:00 local time (US Eastern on this laptop). It runs only
# while Adam is signed in, because it drives his Chrome. Run once from
# PowerShell; re-run after changing the schedule here.
param(
  [string]$Distro = "",
  [string]$Day = "Monday",
  [string]$At = "10:00"
)
$ErrorActionPreference = "Stop"
$name = "jodidaniel.com weekly Chrome PDF saves"
$wslArgs = @()
if ($Distro) { $wslArgs += @("-d", $Distro) }
$wslArgs += @("--", "bash", "-lc", '"~/.local/bin/jodidaniel-chrome-pdf"')
$action = New-ScheduledTaskAction -Execute "wsl.exe" -Argument ($wslArgs -join " ")
$trigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek $Day -At $At
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Hours 2) -MultipleInstances IgnoreNew
$principal = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive
Register-ScheduledTask -TaskName $name -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Force | Out-Null
Get-ScheduledTask -TaskName $name | Select-Object TaskName, State
