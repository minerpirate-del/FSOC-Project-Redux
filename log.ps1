# Usage:  .\log.ps1 "what I did"          -> adds a timestamped line to today's log and commits it
#         .\log.ps1 "what I did" -Push    -> same, then uploads to GitHub
param(
    [Parameter(Mandatory = $true, Position = 0)][string]$Message,
    [switch]$Push
)

$repo = $PSScriptRoot
$now  = Get-Date
$dir  = Join-Path $repo "docs\log"
New-Item -ItemType Directory -Force -Path $dir | Out-Null

$file = Join-Path $dir ($now.ToString("yyyy-MM-dd") + ".md")
if (-not (Test-Path $file)) {
    Set-Content -Path $file -Value ("# " + $now.ToString("yyyy-MM-dd") + "`n")
}

Add-Content -Path $file -Value ("- " + $now.ToString("HH:mm") + " - " + $Message)

$short = if ($Message.Length -gt 60) { $Message.Substring(0,60) + "..." } else { $Message }
git -C $repo add docs/log
git -C $repo commit -m "log: $short"
if ($Push) { git -C $repo push }
