# Bring back the desktop sessions of one project from other Claude accounts into the current account.
# -List: only print what can be restored (safe while the app is open).
# Restore: one command. If the Claude app is open, it is closed, the sessions are restored, and the app reopens by itself
# (closing it interrupts every running session). Copies records only (never deletes); backs up the target folder first.
# Usage: powershell -ExecutionPolicy Bypass -File restore-sessions.ps1 -Project "D:\Work\My_Game" [-List] [-Only "Boss fight","Unity upgrade"]
param(
  [Parameter(Mandatory = $true)][string]$Project,
  [string[]]$Only = @(),
  [string]$Target = "",
  [switch]$List,
  [switch]$Undelete,  # also bring back sessions deleted from the sidebar (removes their deleted_ markers)
  [switch]$Detached   # internal: the background copy that closes/reopens Claude
)
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$reopen = $false
if ($Detached) {
  Start-Transcript -Path (Join-Path $env:TEMP "restore-sessions.log") -Force | Out-Null
  if ($Only.Count -eq 1) { $Only = $Only[0] -split '\|' }
}
# any error after Claude was closed must still reopen it
trap {
  Write-Host "ERROR: $_" -ForegroundColor Red
  if ($reopen) { Start-Process "explorer.exe" "shell:AppsFolder\$((Get-StartApps | Where-Object Name -eq 'Claude' | Select-Object -First 1).AppID)" }
  if ($Detached) { Stop-Transcript | Out-Null }
  exit 1
}

# newer app: %LOCALAPPDATA%\Claude-Data\claude_*\claude-code-sessions; older app: %APPDATA%\Claude\claude-code-sessions
$roots = @(Get-ChildItem "$env:LOCALAPPDATA\Claude-Data" -Directory -Filter "claude_*" -ErrorAction SilentlyContinue |
  ForEach-Object { Join-Path $_.FullName "claude-code-sessions" }) + @("$env:APPDATA\Claude\claude-code-sessions")
$root = $roots | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $root) { Write-Host "claude-code-sessions not found" -ForegroundColor Red; exit 1 }

$all = Get-ChildItem $root -Recurse -File -Filter "local_*.json"
if (-not $Target) {
  # current account = oauthAccount in ~/.claude.json (same as the Code tab uses for its folder)
  $acct = (Get-Content "$env:USERPROFILE\.claude.json" -Raw -Encoding UTF8 | ConvertFrom-Json).oauthAccount
  if (-not $acct.accountUuid -or -not $acct.organizationUuid) { Write-Host "No signed-in account in ~/.claude.json; pass -Target" -ForegroundColor Red; exit 1 }
  $Target = Join-Path (Join-Path $root $acct.accountUuid) $acct.organizationUuid
  if (-not $List -and -not (Test-Path $Target)) { New-Item -ItemType Directory $Target | Out-Null }
}
Write-Host "Target (current account): $Target"

$slug = ($Project -replace '[^A-Za-z0-9]', '-')
$tdir = Join-Path $env:USERPROFILE ".claude\projects\$slug"

$have = @{}; $tgt = @{}
Get-ChildItem $Target -File -Filter "local_*.json" -ErrorAction SilentlyContinue | ForEach-Object {
  try { $x = Get-Content $_.FullName -Raw -Encoding UTF8 | ConvertFrom-Json; $have[$x.cliSessionId] = $true; $tgt[$x.sessionId] = $x.title } catch {}
}

# restorable = this project's records in other account folders, not already in the target (one per transcript)
$cands = @(); $seen = @{}
foreach ($f in ($all | Where-Object { $_.DirectoryName -ne $Target } | Sort-Object LastWriteTime -Descending)) {
  try { $r = Get-Content $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json } catch { continue }
  if ($r.cwd -ne $Project -or $r.isArchived) { continue }
  $id = $f.Name -replace '^local_|\.json$', ''
  if ($have[$r.cliSessionId] -or $seen[$r.cliSessionId] -or (Test-Path (Join-Path $Target $f.Name)) -or (-not $Undelete -and (Test-Path (Join-Path $Target "deleted_$id")))) { continue }
  $seen[$r.cliSessionId] = $true
  $cands += [pscustomobject]@{ f = $f; r = $r }
}

if ($List) {
  # tree: parents first, children indented under them (spawnedFrom.sessionId -> parent)
  $ids = @{}; foreach ($c in $cands) { $ids[$c.r.sessionId] = $true }
  function Show-Node($c, $depth) {
    $t = [DateTimeOffset]::FromUnixTimeMilliseconds([int64]$c.r.lastActivityAt).LocalDateTime.ToString("yyyy-MM-dd HH:mm")
    $p = $c.r.spawnedFrom.sessionId
    $note = if ($depth -eq 0 -and $p -and $tgt[$p]) { " (phiên con của '$($tgt[$p])', đã có)" } else { "" }
    Write-Host ("{0}{1}{2} | {3} | {4}" -f ("    " * $depth), $c.r.title, $note, $t, $c.r.sessionId)
    foreach ($k in $cands) { if ($k.r.spawnedFrom.sessionId -eq $c.r.sessionId) { Show-Node $k ($depth + 1) } }
  }
  foreach ($c in $cands) { if (-not ($c.r.spawnedFrom.sessionId -and $ids[$c.r.spawnedFrom.sessionId])) { Show-Node $c 0 } }
  Write-Host "$($cands.Count) session(s) can be restored."
  exit 0
}

# One command does it all: if the desktop app is open, a detached copy of this script closes it,
# restores, and reopens it (Claude rewrites the session folder on exit, so it must be closed first).
function Get-DesktopApp { Get-Process -Name "Claude" -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path -notlike "*\claude-code\*" } }
if (Get-DesktopApp) {
  if (-not $Detached) {
    $log = Join-Path $env:TEMP "restore-sessions.log"
    $args2 = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`" -Project `"$Project`" -Detached"
    if ($Only.Count) { $args2 += " -Only `"$(($Only -replace '"', '') -join '|')`"" }
    if ($PSBoundParameters.ContainsKey('Target')) { $args2 += " -Target `"$Target`"" }
    # Win32_Process.Create starts it outside Claude's process tree, so it survives Claude closing
    $r = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = "powershell.exe $args2" }
    if ($r.ReturnValue -ne 0) { Write-Host "Could not start the background restore (code $($r.ReturnValue))." -ForegroundColor Red; exit 1 }
    Write-Host "Claude will close in a few seconds, restore the sessions, then reopen by itself. Log: $log" -ForegroundColor Green
    exit 0
  }
  Start-Sleep -Seconds 5   # let the calling session finish its reply
  # polite close first; a child already gone makes taskkill fail, which must not abort under EAP=Stop
  Get-DesktopApp | ForEach-Object { try { & taskkill.exe /PID $_.Id 2>&1 | Out-Null } catch {} }
  for ($i = 0; $i -lt 20 -and (Get-DesktopApp); $i++) { Start-Sleep -Seconds 1 }
  Get-DesktopApp | Stop-Process -Force -ErrorAction SilentlyContinue
  for ($i = 0; $i -lt 20 -and (Get-DesktopApp); $i++) { Start-Sleep -Seconds 1 }
  if (Get-DesktopApp) { Write-Host "Claude did not close; nothing changed." -ForegroundColor Red; exit 1 }
  $reopen = $true
}
function Exit-Restore($code) {
  if ($reopen) { Start-Process "explorer.exe" "shell:AppsFolder\$((Get-StartApps | Where-Object Name -eq 'Claude' | Select-Object -First 1).AppID)" }
  if ($Detached) { Stop-Transcript | Out-Null }
  exit $code
}

# -Only picks sessions by title words, then pulls in all their child sessions
$sel = @{}
foreach ($c in $cands) {
  $t = $c.r.title
  # an exact session id (local_...) also works, for titles that repeat
  if ($Only.Count -eq 0 -or ($Only | Where-Object { $t -like "*$_*" -or $_ -eq $c.r.sessionId })) { $sel[$c.r.sessionId] = $true }
}
# parents already restored earlier still pull in their children
foreach ($k in $tgt.Keys) { $t = $tgt[$k]; if ($Only.Count -gt 0 -and ($Only | Where-Object { $t -like "*$_*" })) { $sel[$k] = $true } }
do {
  $added = $false
  foreach ($c in $cands) {
    $p = $c.r.spawnedFrom.sessionId
    if ($p -and $sel[$p] -and -not $sel[$c.r.sessionId]) { $sel[$c.r.sessionId] = $true; $added = $true }
  }
} while ($added)
if (-not ($cands | Where-Object { $sel[$_.r.sessionId] })) { Write-Host "Nothing to restore."; Exit-Restore 0 }

$backup = "$root-backup-$(Get-Date -Format yyyyMMdd-HHmmss)"
Copy-Item $Target $backup -Recurse
Write-Host "Backup: $backup"

$n = 0
foreach ($c in $cands) {
  if (-not $sel[$c.r.sessionId]) { continue }
  # the app hides a session that has a deleted_<local id> or deleted_<transcript id> marker (backup holds them)
  foreach ($m in @(($c.r.sessionId -replace '^local_', ''), $c.r.cliSessionId)) { Remove-Item (Join-Path $Target "deleted_$m") -ErrorAction SilentlyContinue }
  Copy-Item $c.f.FullName $Target
  # put the transcript back if resume-clause-skill had moved it to _resumed
  $cli = $c.r.cliSessionId
  if ($cli -and -not (Test-Path "$tdir\$cli.jsonl") -and (Test-Path "$tdir\_resumed\$cli.jsonl")) {
    Move-Item "$tdir\_resumed\$cli.jsonl" $tdir
    if (Test-Path "$tdir\_resumed\$cli") { Move-Item "$tdir\_resumed\$cli" $tdir }
  }
  if (-not (Test-Path "$tdir\$cli.jsonl")) { Write-Host "  warning: transcript $cli.jsonl not found" -ForegroundColor Yellow }
  Write-Host "restored: $($c.r.title)" -ForegroundColor Green
  $n++
}
Write-Host "$n session(s) restored."
Exit-Restore 0
