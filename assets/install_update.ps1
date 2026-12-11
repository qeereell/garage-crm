param([Parameter(Mandatory)][string]$PlanPath)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$plan = Get-Content -Raw -Encoding UTF8 -LiteralPath $PlanPath | ConvertFrom-Json
$installed = [IO.Path]::GetFullPath([string]$plan.installed)
$source = [IO.Path]::GetFullPath([string]$plan.source)
$run = Get-Process -Id ([int]$plan.currentProcess)
$allowed = @('garage_crm.exe', 'flutter_windows.dll', 'sqlite3.dll',
  'file_selector_windows_plugin.dll', 'url_launcher_windows_plugin.dll',
  'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll', 'data')
if (@($plan.entries).Count -ne $allowed.Count -or
    @($plan.entries | Where-Object { $_ -cnotin $allowed }).Count -ne 0 -or
    @($plan.entries | Sort-Object -Unique).Count -ne $allowed.Count) {
  throw 'Invalid update layout'
}
function Get-ChildPath([string]$directory, [string]$name) {
  $path = [IO.Path]::GetFullPath((Join-Path $directory $name))
  if (-not ([IO.Path]::GetDirectoryName($path).Equals($directory, [StringComparison]::OrdinalIgnoreCase))) {
    throw 'Invalid update path'
  }
  $item = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
  if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
    throw 'Update paths cannot be links'
  }
  return $path
}
function Move-UpdateEntry([string]$from, [string]$to, [string]$entry) {
  $old = Get-ChildPath $from $entry
  $next = Get-ChildPath $to $entry
  if ($entry -eq 'data') {
    [IO.Directory]::Move($old, $next)
  } else {
    [IO.File]::Move($old, $next)
  }
}
$packageExe = Get-Item -LiteralPath (Get-ChildPath $source 'garage_crm.exe')
if ($packageExe.VersionInfo.ProductVersion.Split('+')[0] -ne $plan.version) {
  throw 'Package executable version does not match the release'
}
function Get-PayloadHash([string]$root) {
  $hash = [Security.Cryptography.SHA256]::Create()
  try {
    $stream = [IO.File]::OpenRead((Join-Path $root 'data/app.so'))
    try { return [BitConverter]::ToString($hash.ComputeHash($stream)) }
    finally { $stream.Dispose() }
  } finally { $hash.Dispose() }
}
$expectedPayload = Get-PayloadHash $source
$size = (Get-ChildItem -LiteralPath $source -Recurse -File | Measure-Object Length -Sum).Sum
$drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($installed))
if ($drive.AvailableFreeSpace -lt ($size + 1MB)) { throw 'GARAGE_DISK_FULL' }

$job = Get-ChildPath $installed ('.garage-update-' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($job) | Out-Null
$incoming = [IO.Directory]::CreateDirectory((Get-ChildPath $job 'incoming')).FullName
$previous = [IO.Directory]::CreateDirectory((Get-ChildPath $job 'previous')).FullName
$failed = [IO.Directory]::CreateDirectory((Get-ChildPath $job 'failed')).FullName
foreach ($entry in $allowed) {
  $item = Get-ChildPath $source $entry
  $null = Get-ChildPath $installed $entry
  Copy-Item -LiteralPath $item -Destination (Get-ChildPath $incoming $entry) -Recurse
}
[IO.File]::WriteAllText([string]$plan.ready, '')
if (-not $run.WaitForExit(60000)) { throw 'Application did not close' }

$backedUp = [Collections.Generic.List[string]]::new()
$activated = [Collections.Generic.List[string]]::new()
try {
  foreach ($entry in $allowed) {
    if (Test-Path -LiteralPath (Get-ChildPath $installed $entry)) {
      Move-UpdateEntry $installed $previous $entry
      $backedUp.Add($entry)
    }
  }
  foreach ($entry in $allowed) {
    Move-UpdateEntry $incoming $installed $entry
    $activated.Add($entry)
  }
  if ((Get-PayloadHash $installed) -ne $expectedPayload) {
    throw 'Installed application checksum differs from the release'
  }
  $newProcess = Start-Process -PassThru -FilePath (Get-ChildPath $installed 'garage_crm.exe') -WorkingDirectory $installed
  if ($newProcess.WaitForExit(2000) -and $newProcess.ExitCode -ne 0) {
    throw "Updated application exited with code $($newProcess.ExitCode)"
  }
} catch {
  foreach ($entry in $activated) { Move-UpdateEntry $installed $failed $entry }
  foreach ($entry in $backedUp) { Move-UpdateEntry $previous $installed $entry }
  [IO.File]::WriteAllText((Get-ChildPath $installed '.garage-update-error.txt'), $_.Exception.Message)
  Start-Process -FilePath (Get-ChildPath $installed 'garage_crm.exe') -WorkingDirectory $installed
  throw
}
