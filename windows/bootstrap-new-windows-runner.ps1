#Requires -RunAsAdministrator
<#
.SYNOPSIS
  새 Windows 서버: Docker 확인, ALTOSEC_* 시스템 변수, 방화벽 80, GitHub self-hosted runner 설치·등록, Local System + docker-users(SYSTEM).

.DESCRIPTION
  비공개 GHCR 정책: 컨테이너 기동은 GitHub Deploy 워크플로를 실행한다.
  파라미터 없이 실행(예: iex(irm raw URL))하면 필수 값은 Read-Host 로 묻는다.

.PARAMETER DeployDomainFqdn
  공개 FQDN. 비우면 대화형 입력.

.PARAMETER RunnerName
  러너 고유 이름. 비우면 대화형 입력.

.PARAMETER RegistrationToken
  GitHub 등록 토큰. 비우면 대화형 입력.

.PARAMETER RepoUrl
  기본 https://github.com/alto-sec/Altosec-proxy-server (Enter 유지)

.PARAMETER RunnerRoot
  기본 C:\actions-runner

.PARAMETER DeployDir
  기본 C:\altosec-deploy
#>
[CmdletBinding()]
param(
    [string] $DeployDomainFqdn = '',
    [string] $RunnerName = '',
    [string] $RegistrationToken = '',
    [string] $RepoUrl = '',
    [string] $RunnerRoot = '',
    [string] $DeployDir = ''
)

$ErrorActionPreference = 'Stop'

function Read-WithDefault {
    param(
        [string] $Prompt,
        [string] $Default
    )
    $hint = if ($null -ne $Default -and $Default -ne '') { " [$Default]" } else { '' }
    $line = Read-Host "$Prompt$hint"
    if ([string]::IsNullOrWhiteSpace($line)) { return $Default }
    return $line.Trim()
}

if ([string]::IsNullOrWhiteSpace($DeployDomainFqdn)) {
    $DeployDomainFqdn = Read-Host 'Public FQDN (DNS A -> this host; ALTOSEC_DEPLOY_DOMAIN)'
}
if ([string]::IsNullOrWhiteSpace($RunnerName)) {
    $RunnerName = Read-Host 'Runner name (unique on GitHub)'
}
if ([string]::IsNullOrWhiteSpace($RegistrationToken)) {
    $RegistrationToken = Read-Host 'Registration token (GitHub -> New self-hosted runner)'
}

if ([string]::IsNullOrWhiteSpace($RepoUrl)) {
    $RepoUrl = Read-WithDefault -Prompt 'Runner repo URL' -Default 'https://github.com/alto-sec/Altosec-proxy-server'
}
if ([string]::IsNullOrWhiteSpace($RunnerRoot)) {
    $RunnerRoot = Read-WithDefault -Prompt 'Runner install folder' -Default 'C:\actions-runner'
}
if ([string]::IsNullOrWhiteSpace($DeployDir)) {
    $DeployDir = Read-WithDefault -Prompt 'Deploy extract folder (ALTOSEC_DEPLOY_DIR)' -Default 'C:\altosec-deploy'
}

if ([string]::IsNullOrWhiteSpace($DeployDomainFqdn)) { throw 'FQDN is required.' }
if ([string]::IsNullOrWhiteSpace($RunnerName)) { throw 'Runner name is required.' }
if ([string]::IsNullOrWhiteSpace($RegistrationToken)) { throw 'Registration token is required.' }

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    throw 'Docker CLI 가 없습니다. Docker Desktop 설치·기동 후 docker version 으로 확인하세요.'
}

[Environment]::SetEnvironmentVariable('ALTOSEC_DEPLOY_DOMAIN', $DeployDomainFqdn.Trim(), 'Machine')
[Environment]::SetEnvironmentVariable('ALTOSEC_DEPLOY_DIR', $DeployDir.Trim(), 'Machine')
Write-Host "Machine env: ALTOSEC_DEPLOY_DOMAIN=$($DeployDomainFqdn.Trim()) ALTOSEC_DEPLOY_DIR=$($DeployDir.Trim())"

try {
    Add-LocalGroupMember -Group 'docker-users' -Member 'NT AUTHORITY\SYSTEM'
} catch {
    if ($_.Exception.Message -notmatch 'already a member') { throw }
}

$fwName = 'AltosecProxyACME80'
if (-not (Get-NetFirewallRule -Name $fwName -ErrorAction SilentlyContinue)) {
    New-NetFirewallRule -Name $fwName -DisplayName 'Altosec proxy ACME HTTP-01 (TCP 80 inbound)' `
        -Direction Inbound -Protocol TCP -LocalPort 80 -Action Allow -Profile Any | Out-Null
    Write-Host "Created firewall rule $fwName (TCP 80)."
}

if (-not (Test-Path (Join-Path $RunnerRoot 'config.cmd'))) {
    New-Item -ItemType Directory -Force -Path $RunnerRoot | Out-Null
    $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/actions/runner/releases/latest' `
        -Headers @{ 'User-Agent' = 'Altosec-Windows-Bootstrap' }
    $asset = $rel.assets | Where-Object { $_.name -match '^actions-runner-win-x64-[\d.]+\.zip$' } | Select-Object -First 1
    if (-not $asset) { throw 'Could not find actions-runner-win-x64 zip in latest release.' }
    $zip = Join-Path $env:TEMP $asset.name
    Write-Host "Downloading $($asset.name) ..."
    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zip
    Expand-Archive -Path $zip -DestinationPath $RunnerRoot -Force
    Remove-Item $zip -Force
}

Push-Location $RunnerRoot
if (-not (Test-Path '.\.runner')) {
    $cfg = Join-Path $RunnerRoot 'config.cmd'
    $proc = Start-Process -FilePath $cfg -WorkingDirectory $RunnerRoot -ArgumentList @(
        '--url', $RepoUrl,
        '--token', $RegistrationToken,
        '--name', $RunnerName,
        '--labels', 'self-hosted,Windows,altosec-proxy-node',
        '--unattended',
        '--runasservice'
    ) -Wait -PassThru -NoNewWindow
    if ($proc.ExitCode -ne 0) { throw "config.cmd failed with exit $($proc.ExitCode)" }
    Write-Host 'Runner registered as service.'
} else {
    Write-Host 'Runner already configured (.runner exists). Skipping config.cmd.'
}
Pop-Location

Get-CimInstance Win32_Service -Filter "Name LIKE 'actions.runner%'" | ForEach-Object {
    & sc.exe config $_.Name obj= LocalSystem | Out-Null
    Write-Host "Set $($_.Name) logon to Local System."
}

Get-Service 'actions.runner*' | Restart-Service
Write-Host 'Done. GitHub → Runners 에서 Idle 인지 확인한 뒤 Deploy 워크플로를 실행하세요.'
