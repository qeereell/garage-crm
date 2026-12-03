$ErrorActionPreference = 'Stop'
$root = [IO.Directory]::CreateTempSubdirectory('garage-installer-test-').FullName
$script = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../assets/install_update.ps1')).Path
$entries = @('garage_crm.exe', 'flutter_windows.dll', 'sqlite3.dll',
  'file_selector_windows_plugin.dll', 'url_launcher_windows_plugin.dll',
  'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll', 'data')
function Get-Process([int]$Id) {
  $fixture = [pscustomobject]@{ Id = $Id }
  $fixture | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { return $true }
  $fixture
}
function Start-Process([string]$FilePath, [string]$WorkingDirectory) {
  $fileVersion = [IO.File]::ReadAllText($FilePath)
  $launches.Add($fileVersion)
  if ($failRestart -and $fileVersion -eq 'updated') { throw 'Fixture launch failure' }
}
try {
  foreach ($failRestart in @($false, $true)) {
    $fixture = Join-Path $root "case-$failRestart"
    $installed = Join-Path $fixture 'installed'
    $source = Join-Path $fixture 'source'
    $launches = [Collections.Generic.List[string]]::new()
    foreach ($directory in @($installed,$source)) {
      [IO.Directory]::CreateDirectory((Join-Path $directory 'data')) | Out-Null
      $tag = if ($directory -eq $installed) { 'previous' } else { 'updated' }
      foreach ($entry in $entries) {
        $path = if ($entry -eq 'data') { Join-Path $directory 'data/app.so' } else { Join-Path $directory $entry }
        [IO.File]::WriteAllText($path,$tag)
      }
    }
    $db = Join-Path $installed 'garage_crm.db'
    [IO.File]::WriteAllText($db, 'database fixture')
    $hashBefore = (Get-FileHash -LiteralPath $db).Hash
    $plan = Join-Path $fixture 'plan.json'
    $ready = Join-Path $fixture 'ready'
    @{currentProcess = $PID; installed = $installed; source = $source; entries = $entries; ready = $ready} |
      ConvertTo-Json | Set-Content -Encoding utf8 -LiteralPath $plan
    try {
      & $script -PlanPath $plan
      if ($failRestart) { throw 'Expected a fixture failure' }
    } catch {
      if (-not $failRestart -or $_.Exception.Message -ne 'Fixture launch failure') { throw }
    }
    $expected = if ($failRestart) { 'previous' } else { 'updated' }
    if ($launches[$launches.Count - 1] -ne $expected) { throw 'Wrong version started' }
    if (-not (Test-Path -LiteralPath $ready)) { throw 'Missing readiness marker' }
    foreach ($entry in $entries) {
      $path = if ($entry -eq 'data') { Join-Path $installed 'data/app.so' } else { Join-Path $installed $entry }
      if ([IO.File]::ReadAllText($path) -ne $expected) { throw "Wrong installed file after switch: $entry" }
    }
    if ((Get-FileHash -LiteralPath $db).Hash -ne $hashBefore) { throw 'Database changed during update' }
  }
  'Updater moves verified files and restores the original bundle on launch failure.'
} finally {
  $full = (Resolve-Path -LiteralPath $root).Path
  $temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
  if ([IO.Path]::GetDirectoryName($full) -eq $temp -and
      [IO.Path]::GetFileName($full).StartsWith('garage-installer-test-')) {
    Remove-Item -LiteralPath $full -Recurse -Force
  }
}
