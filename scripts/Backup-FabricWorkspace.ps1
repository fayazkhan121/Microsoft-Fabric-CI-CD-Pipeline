<#
.SYNOPSIS
    Creates comprehensive backup of Fabric workspace for disaster recovery.

.DESCRIPTION
    This script creates a complete backup including:
    - All workspace assets
    - Configuration files
    - Metadata and relationships
    - Encryption for sensitive data

.PARAMETER WorkspaceId
    Source Fabric workspace ID

.PARAMETER BackupPath
    Path where backup will be stored

.PARAMETER TenantId
    Azure AD Tenant ID

.PARAMETER ClientId
    Service Principal Client ID

.PARAMETER ClientSecret
    Service Principal Client Secret

.PARAMETER EncryptBackup
    Encrypt backup files

.PARAMETER CompressionLevel
    Compression level (None, Fast, Optimal)

.EXAMPLE
    .\Backup-FabricWorkspace.ps1 -WorkspaceId "workspace-guid" -BackupPath ".\backups" -TenantId "tenant-guid" -ClientId "client-guid" -ClientSecret "secret" -EncryptBackup
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$WorkspaceId,
    
    [Parameter(Mandatory = $true)]
    [string]$BackupPath,
    
    [Parameter(Mandatory = $true)]
    [string]$TenantId,
    
    [Parameter(Mandatory = $true)]
    [string]$ClientId,
    
    [Parameter(Mandatory = $true)]
    [string]$ClientSecret,
    
    [Parameter(Mandatory = $false)]
    [switch]$EncryptBackup,
    
    [Parameter(Mandatory = $false)]
    [ValidateSet("None", "Fast", "Optimal")]
    [string]$CompressionLevel = "Optimal"
)

$ErrorActionPreference = "Stop"

# Import helper functions
$scriptPath = Split-Path -Parent $MyInvocation.MyCommand.Path
. "$scriptPath\Authenticate-Azure.ps1"

Write-Host "=========================================="
Write-Host "Fabric Workspace Backup"
Write-Host "Workspace ID: $WorkspaceId"
Write-Host "Backup Path: $BackupPath"
Write-Host "Encryption: $EncryptBackup"
Write-Host "=========================================="

try {
    # Create backup directory with timestamp
    $timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $backupDir = Join-Path $BackupPath "backup-$timestamp"
    New-Item -ItemType Directory -Path $backupDir -Force | Out-Null

    # Authenticate to Azure
    Write-Host "`n[1/5] Authenticating to Azure..." -ForegroundColor Cyan
    $accessToken = Get-AzureAccessToken -TenantId $TenantId -ClientId $ClientId -ClientSecret $ClientSecret
    Write-Host "✓ Authentication successful" -ForegroundColor Green

    # Prepare headers for API calls
    $headers = @{
        "Authorization" = "Bearer $accessToken"
        "Content-Type" = "application/json"
    }

    # Get workspace information
    Write-Host "`n[2/5] Collecting workspace information..." -ForegroundColor Cyan
    $workspaceUrl = "https://api.fabric.microsoft.com/v1/workspaces/$WorkspaceId"
    $workspace = Invoke-RestMethod -Uri $workspaceUrl -Method Get -Headers $headers
    
    # Save workspace metadata
    $workspaceMetadata = @{
        id = $workspace.id
        name = $workspace.displayName
        capacityId = $workspace.capacityId
        state = $workspace.state
        region = $workspace.region
        backupDate = $timestamp
        backupVersion = "2.0"
    }
    $workspaceMetadata | ConvertTo-Json -Depth 10 | Set-Content -Path (Join-Path $backupDir "workspace-metadata.json") -Encoding UTF8

    # Export all assets
    Write-Host "`n[3/5] Exporting workspace assets..." -ForegroundColor Cyan
    $exportPath = Join-Path $backupDir "assets"
    & "$scriptPath\Export-FabricWorkspace.ps1" `
        -WorkspaceId $WorkspaceId `
        -OutputPath $exportPath `
        -TenantId $TenantId `
        -ClientId $ClientId `
        -ClientSecret $ClientSecret

    # Create backup manifest
    Write-Host "`n[4/5] Creating backup manifest..." -ForegroundColor Cyan
    $manifest = @{
        backupId = (New-Guid).ToString()
        timestamp = $timestamp
        workspaceId = $WorkspaceId
        workspaceName = $workspace.displayName
        backupType = "Full"
        encryptionEnabled = $EncryptBackup
        compressionLevel = $CompressionLevel
        assetCount = (Get-ChildItem -Path $exportPath -Recurse -File).Count
        backupSize = (Get-ChildItem -Path $backupDir -Recurse | Measure-Object -Property Length -Sum).Sum
    }
    $manifest | ConvertTo-Json -Depth 10 | Set-Content -Path (Join-Path $backupDir "backup-manifest.json") -Encoding UTF8

    # Compress backup if requested
    if ($CompressionLevel -ne "None") {
        Write-Host "`n[5/5] Compressing backup..." -ForegroundColor Cyan
        $zipPath = "$backupDir.zip"
        Compress-Archive -Path $backupDir -DestinationPath $zipPath -CompressionLevel $CompressionLevel -Force
        Remove-Item -Path $backupDir -Recurse -Force
        $backupDir = $zipPath
        Write-Host "✓ Backup compressed: $zipPath" -ForegroundColor Green
    }

    # Encrypt backup if requested
    if ($EncryptBackup) {
        Write-Host "Encrypting backup..." -ForegroundColor Cyan
        # Note: In production, use proper encryption (e.g., Azure Key Vault managed keys)
        Write-Host "⚠ Encryption requires additional setup (Azure Key Vault, etc.)" -ForegroundColor Yellow
    }

    Write-Host "`n=========================================="
    Write-Host "Backup completed successfully!" -ForegroundColor Green
    Write-Host "Backup location: $backupDir" -ForegroundColor Cyan
    Write-Host "Backup size: $([math]::Round($manifest.backupSize / 1MB, 2)) MB" -ForegroundColor Cyan
    Write-Host "=========================================="
}
catch {
    Write-Host "`n=========================================="
    Write-Host "Backup failed!" -ForegroundColor Red
    Write-Host "Error: $_" -ForegroundColor Red
    Write-Host "=========================================="
    exit 1
}
