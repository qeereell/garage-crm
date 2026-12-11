param(
  [Parameter(Mandatory)][string]$ReleaseDirectory,
  [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9._-]+$')][string]$PackageName
)
$ErrorActionPreference = 'Stop'
$compiled = Join-Path $ReleaseDirectory '../../../app.so'
if (Test-Path -LiteralPath $compiled) {
  $runtime = Join-Path $ReleaseDirectory 'data/app.so'
  if ((Get-FileHash -LiteralPath $compiled).Hash -ne (Get-FileHash -LiteralPath $runtime).Hash) {
    throw 'Windows release payload differs from the compiled application'
  }
}
$root = Split-Path -Parent $PSScriptRoot
$builds = Join-Path $root 'output/builds'
$package = Join-Path $builds $PackageName
$zip = "$package.zip"
if ((Test-Path -LiteralPath $package) -or (Test-Path -LiteralPath $zip)) {
  throw "Package already exists: $package"
}
New-Item -ItemType Directory -Path $package | Out-Null
foreach ($entry in @('garage_crm.exe','flutter_windows.dll','sqlite3.dll',
  'file_selector_windows_plugin.dll','url_launcher_windows_plugin.dll','data')) {
  Copy-Item -LiteralPath (Join-Path $ReleaseDirectory $entry) -Destination $package -Recurse
}
$control = Join-Path $builds 'GarageCRM-Windows-x64-test-2026-12-03'
foreach ($runtime in @('msvcp140.dll','vcruntime140.dll','vcruntime140_1.dll')) {
  $original = Join-Path $control $runtime
  if ((Get-AuthenticodeSignature -FilePath $original).Status -ne 'Valid') {
    throw "Microsoft runtime signature verification failed: $runtime"
  }
  Copy-Item -LiteralPath $original -Destination $package
}
foreach ($entry in @('garage_crm.exe','flutter_windows.dll','sqlite3.dll','data/app.so',
  'data/icudtl.dat','data/flutter_assets/assets/car_database.json')) {
  if (-not (Test-Path -LiteralPath (Join-Path $package $entry) -PathType Leaf)) {
    throw "Missing runtime file: $entry"
  }
}
Compress-Archive -LiteralPath $package -DestinationPath $zip -CompressionLevel Optimal
Add-Type -AssemblyName System.IO.Compression.FileSystem
$bundle = [IO.Compression.ZipFile]::OpenRead($zip)
try {
  $paths = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
  foreach ($entry in $bundle.Entries) {
    if (-not $entry.Name) { continue }
    $name = $entry.FullName.Replace('\','/')
    if (-not $name.StartsWith("$PackageName/")) { throw "Unexpected ZIP path: $name" }
    $relative = $name.Substring($PackageName.Length + 1)
    if (-not $paths.Add($relative)) { throw "Duplicate ZIP path: $relative" }
    $stream = $entry.Open()
    try {
      $zipHash = (Get-FileHash -InputStream $stream).Hash
    } finally { $stream.Dispose() }
    if ($zipHash -ne (Get-FileHash -LiteralPath (Join-Path $package $relative)).Hash) {
      throw "Entry differs from build: $relative"
    }
  }
  if ($paths.Count -ne @(Get-ChildItem -LiteralPath $package -Recurse -File).Count) {
    throw 'ZIP manifest differs from build'
  }
} finally { $bundle.Dispose() }
$exe = Join-Path $package 'garage_crm.exe'
$binary = [IO.File]::ReadAllBytes($exe)
$pe = [BitConverter]::ToInt32($binary,60)
if ([BitConverter]::ToUInt16($binary,$pe + 4) -ne 0x8664) { throw 'Expected an AMD64 EXE' }
[pscustomobject]@{
  Zip = $zip
  Hash = (Get-FileHash -LiteralPath $zip).Hash
  FileCount = $paths.Count
  Version = (Get-Item -LiteralPath $exe).VersionInfo.ProductVersion
}
