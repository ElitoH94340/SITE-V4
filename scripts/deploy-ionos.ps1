#Requires -Version 5.1
<#
.SYNOPSIS
  Build statique IONOS + exploration SFTP, sauvegarde distante, upload de out/, tests HTTP.

.DESCRIPTION
  Identifiants via variables d'environnement ou scripts/ionos.local.env (non versionné).
  Par défaut : build + liste la racine SFTP (aucun upload, aucune suppression).

  Étapes typiques :
    1. .\scripts\deploy-ionos.ps1 -ListRemote
    2. Définir IONOS_SFTP_REMOTE_PATH après validation
    3. .\scripts\deploy-ionos.ps1 -BackupRemote
    4. .\scripts\deploy-ionos.ps1 -Deploy -UploadConfirmed
    5. .\scripts\deploy-ionos.ps1 -SmokeTest
#>
param(
  [switch] $SkipBuild,
  [switch] $ListRemote,
  [switch] $BackupRemote,
  [switch] $Deploy,
  [switch] $UploadConfirmed,
  [switch] $SmokeTest
)

$ErrorActionPreference = 'Stop'
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$OutDir = Join-Path $ProjectRoot 'out'
$EnvFile = Join-Path $PSScriptRoot 'ionos.local.env'
$BackupRoot = Join-Path $ProjectRoot 'backups-ionos'

function Import-IonosEnv {
  if (Test-Path $EnvFile) {
    Get-Content $EnvFile | ForEach-Object {
      if ($_ -match '^\s*#' -or $_ -match '^\s*$') { return }
      $pair = $_ -split '=', 2
      if ($pair.Count -eq 2) {
        $key = $pair[0].Trim()
        $val = $pair[1].Trim()
        $existing = Get-Item -Path "Env:$key" -ErrorAction SilentlyContinue
        if ($existing -and -not [string]::IsNullOrWhiteSpace($existing.Value)) { return }
        Set-Item -Path "Env:$key" -Value $val
      }
    }
  }
}

function Get-IonosConfig {
  $cfg = [ordered]@{
    Host       = $env:IONOS_SFTP_HOST
    User       = $env:IONOS_SFTP_USER
    Password   = $env:IONOS_SFTP_PASSWORD
    Port       = if ($env:IONOS_SFTP_PORT) { [int]$env:IONOS_SFTP_PORT } else { 22 }
    RemotePath = $env:IONOS_SFTP_REMOTE_PATH
    SiteUrl    = ($env:IONOS_SITE_URL).TrimEnd('/')
  }
  foreach ($req in @('Host', 'User', 'Password')) {
    if ([string]::IsNullOrWhiteSpace($cfg[$req])) {
      throw "Variable manquante : IONOS_SFTP_$req (env ou scripts/ionos.local.env)"
    }
  }
  return $cfg
}

function Ensure-PoshSsh {
  if (Get-Module -ListAvailable -Name Posh-SSH) { return }
  Write-Host 'Installation du module PowerShell Posh-SSH (CurrentUser)...'
  Set-PSRepository -Name PSGallery -InstallationPolicy Trusted -ErrorAction SilentlyContinue
  Install-Module -Name Posh-SSH -Scope CurrentUser -Force -AllowClobber
}

function Connect-IonosSftpSession {
  param($Config)
  Ensure-PoshSsh
  Import-Module Posh-SSH
  $cred = New-Object System.Management.Automation.PSCredential(
    $Config.User,
    (ConvertTo-SecureString $Config.Password -AsPlainText -Force)
  )
  $session = New-SFTPSession -ComputerName $Config.Host -Port $Config.Port -Credential $cred -AcceptKey
  if (-not $session) { throw 'Connexion SFTP impossible.' }
  return $session
}

function Format-RemotePath {
  param([string] $Path)
  if ([string]::IsNullOrWhiteSpace($Path)) { return '.' }
  $p = $Path.Trim()
  if ($p -eq '/') { return '/' }
  return $p.TrimEnd('/')
}

function Invoke-ListRemote {
  param($Session, $Config)
  $candidates = @('.', '/', '/public_html', '/htdocs', '/html', '/www')
  $seen = @{}
  Write-Host "`n=== Exploration SFTP ($($Config.Host)) ===`n"
  foreach ($path in $candidates) {
    $key = Format-RemotePath $path
    if ($seen.ContainsKey($key)) { continue }
    $seen[$key] = $true
    try {
      $items = Get-SFTPChildItem -SessionId $Session.SessionId -Path $key -ErrorAction Stop |
        Sort-Object Name
      Write-Host "--- $key ($($items.Count) entrées) ---"
      $items | Select-Object -First 40 | ForEach-Object {
        $kind = if ($_.IsDirectory) { 'DIR ' } else { 'FILE' }
        Write-Host ("  {0} {1}" -f $kind, $_.Name)
      }
      if ($items.Count -gt 40) { Write-Host "  ... ($($items.Count - 40) de plus)" }
      Write-Host ''
    }
    catch {
      Write-Host "--- $key : inaccessible ($($_.Exception.Message)) ---`n"
    }
  }
  if (-not [string]::IsNullOrWhiteSpace($Config.RemotePath)) {
    $rp = Format-RemotePath $Config.RemotePath
    Write-Host "=== Contenu de IONOS_SFTP_REMOTE_PATH ($rp) ===`n"
    Get-SFTPChildItem -SessionId $Session.SessionId -Path $rp |
      Sort-Object Name |
      ForEach-Object {
        $kind = if ($_.IsDirectory) { 'DIR ' } else { 'FILE' }
        Write-Host ("  {0} {1}" -f $kind, $_.Name)
      }
  }
  else {
    Write-Host 'IONOS_SFTP_REMOTE_PATH non défini : choisissez le dossier cible après cette liste, puis relancez avec -BackupRemote / -Deploy.'
  }
}

function Ensure-SftpDirectory {
  param($Session, [string] $RemoteDir)
  $parts = ($RemoteDir -replace '\\', '/' -split '/') | Where-Object { $_ -ne '' }
  $current = ''
  foreach ($part in $parts) {
    $current += "/$part"
    try {
      $null = Get-SFTPChildItem -SessionId $Session.SessionId -Path $current -ErrorAction Stop
    }
    catch {
      New-SFTPSessionDirectory -SessionId $Session.SessionId -Path $current | Out-Null
    }
  }
}

function Get-RemoteFile {
  param($Session, [string] $RemoteFile, [string] $LocalFile)
  $parent = Split-Path -Parent $LocalFile
  if (-not (Test-Path $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
  Get-SFTPFile -SessionId $Session.SessionId -RemoteFile $RemoteFile -LocalPath $LocalFile -Overwrite
}

function Invoke-BackupRemote {
  param($Session, $Config)
  $remote = Format-RemotePath $Config.RemotePath
  if ($remote -eq '.') { throw 'Définissez IONOS_SFTP_REMOTE_PATH avant la sauvegarde.' }
  $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
  $dest = Join-Path $BackupRoot $stamp
  New-Item -ItemType Directory -Path $dest -Force | Out-Null
  Write-Host "Sauvegarde distante : $remote -> $dest"

  $queue = [System.Collections.Generic.Queue[object]]::new()
  $queue.Enqueue(@{ Remote = $remote; Local = $dest })

  while ($queue.Count -gt 0) {
    $node = $queue.Dequeue()
    $children = Get-SFTPChildItem -SessionId $Session.SessionId -Path $node.Remote
    foreach ($child in $children) {
      $childRemote = if ($node.Remote -eq '/') { "/$($child.Name)" } else { "$($node.Remote)/$($child.Name)" }
      $childLocal = Join-Path $node.Local $child.Name
      if ($child.IsDirectory) {
        New-Item -ItemType Directory -Path $childLocal -Force | Out-Null
        $queue.Enqueue(@{ Remote = $childRemote; Local = $childLocal })
      }
      else {
        Write-Host "  dl $childRemote"
        Get-RemoteFile -Session $Session -RemoteFile $childRemote -LocalFile $childLocal
      }
    }
  }
  Write-Host "Sauvegarde terminée : $dest"
}

function Send-LocalDirectory {
  param($Session, [string] $LocalPath, [string] $RemoteBase)
  $remoteBase = Format-RemotePath $RemoteBase
  Ensure-SftpDirectory -Session $Session -RemoteDir $remoteBase

  Get-ChildItem -Path $LocalPath -Recurse -File -Force | ForEach-Object {
    $relative = $_.FullName.Substring($LocalPath.Length).TrimStart('\', '/')
    $remoteParts = ($relative -split '[\\/]')
    $remoteDir = $remoteBase
    if ($remoteParts.Count -gt 1) {
      $sub = ($remoteParts[0..($remoteParts.Count - 2)] -join '/')
      $remoteDir = if ($remoteBase -eq '/') { "/$sub" } else { "$remoteBase/$sub" }
      Ensure-SftpDirectory -Session $Session -RemoteDir $remoteDir
    }
    $remoteFile = if ($remoteBase -eq '/') {
      "/$($remoteParts -join '/')"
    }
    else {
      "$remoteBase/$($remoteParts -join '/')"
    }
    Write-Host "  up $remoteFile"
    Set-SFTPFile -SessionId $Session.SessionId -LocalFile $_.FullName -RemotePath $remoteFile -Overwrite
  }
}

function Invoke-Deploy {
  param($Session, $Config)
  if (-not $UploadConfirmed) {
    throw 'Upload refusé : ajoutez -UploadConfirmed après validation du répertoire cible et de la sauvegarde.'
  }
  $remote = Format-RemotePath $Config.RemotePath
  if ($remote -eq '.') { throw 'Définissez IONOS_SFTP_REMOTE_PATH avant le déploiement.' }
  if (-not (Test-Path $OutDir)) { throw "Dossier out/ introuvable : lancez build:ionos d'abord." }
  Write-Host "Upload : $OutDir -> $remote (écrasement fichier par fichier, pas de suppression distante globale)"
  Send-LocalDirectory -Session $Session -LocalPath $OutDir -RemoteBase $remote
  Write-Host 'Upload terminé.'
}

function Invoke-SmokeTest {
  param($Config)
  if ([string]::IsNullOrWhiteSpace($Config.SiteUrl)) {
    throw 'IONOS_SITE_URL manquant pour les tests HTTP.'
  }
  $paths = @(
    '/',
    '/doublage/',
    '/evenements/',
    '/fabrique/',
    '/formules/',
    '/quest-ce-que-le-doublage/',
    '/TB_VIDEO_PRESENTATION.mp4',
    '/Doublage-Pour-Tous.mp4',
    '/_next/static/chunks/'
  )
  Write-Host "`n=== Tests HTTP $($Config.SiteUrl) ===`n"
  foreach ($path in $paths) {
    $url = "$($Config.SiteUrl)$path"
    try {
      $resp = Invoke-WebRequest -Uri $url -Method Head -MaximumRedirection 5 -TimeoutSec 60
      Write-Host ("{0} {1}" -f [int]$resp.StatusCode, $url)
    }
    catch {
      $code = if ($_.Exception.Response) { [int]$_.Exception.Response.StatusCode } else { 'ERR' }
      Write-Host ("{0} {1}" -f $code, $url)
    }
  }
}

Import-IonosEnv

$runSftp = $ListRemote -or $BackupRemote -or $Deploy
$needBuild = -not $SkipBuild -and ($Deploy -or (-not $runSftp -and -not $SmokeTest))

if ($needBuild) {
  Write-Host 'Build IONOS...'
  Push-Location $ProjectRoot
  npx --yes pnpm@11.17.0 run build:ionos
  Pop-Location
}

if ($runSftp) {
  $config = Get-IonosConfig
  $session = Connect-IonosSftpSession -Config $config
  try {
    if ($ListRemote -or (-not $BackupRemote -and -not $Deploy)) {
      Invoke-ListRemote -Session $session -Config $config
    }
    if ($BackupRemote) {
      Invoke-BackupRemote -Session $session -Config $config
    }
    if ($Deploy) {
      Invoke-Deploy -Session $session -Config $config
    }
  }
  finally {
    Remove-SFTPSession -SessionId $session.SessionId | Out-Null
  }
}

if ($SmokeTest) {
  Invoke-SmokeTest -Config (Get-IonosConfig)
}

if (-not $runSftp -and -not $needBuild -and -not $SmokeTest) {
  Write-Host @'

Usage :
  .\scripts\deploy-ionos.ps1 -ListRemote
  .\scripts\deploy-ionos.ps1 -BackupRemote
  .\scripts\deploy-ionos.ps1 -Deploy -UploadConfirmed
  .\scripts\deploy-ionos.ps1 -SmokeTest

'@
}