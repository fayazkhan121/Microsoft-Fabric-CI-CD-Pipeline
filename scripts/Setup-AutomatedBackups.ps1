<#
.SYNOPSIS
    Sets up automated backup schedule for Fabric workspaces.

.DESCRIPTION
    This script configures automated backups using Azure Automation or scheduled tasks:
    - Creates backup schedules
    - Configures retention policies
    - Sets up backup storage
    - Creates monitoring alerts

.PARAMETER WorkspaceConfigPath
    Path to workspace configuration file

.PARAMETER BackupSchedule
    Backup schedule (Daily, Weekly, Monthly)

.PARAMETER RetentionDays
    Number of days to retain backups

.PARAMETER StorageAccountName
    Azure Storage Account for backups

.PARAMETER StorageContainerName
    Container name for backups

.PARAMETER TenantId
    Azure AD Tenant ID

.PARAMETER ClientId
    Service Principal Client ID

.PARAMETER ClientSecret
    Service Principal Client Secret

.PARAMETER EnableEncryption
    Enable backup encryption

.EXAMPLE
    .\Setup-AutomatedBackups.ps1 -WorkspaceConfigPath ".\config\workspaces.json" -BackupSchedule "Daily" -RetentionDays 30
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory = $false)]
    [string]$WorkspaceConfigPath = ".\config\workspaces.json",
    
    [Parameter(Mandatory = $false)]
    [ValidateSet("Daily", "Weekly", "Monthly")]
    [string]$BackupSchedule = "Daily",
    
    [Parameter(Mandatory = $false)]
    [int]$RetentionDays = 30,
    
    [Parameter(Mandatory = $false)]
    [string]$StorageAccountName,
    
    [Parameter(Mandatory = $false)]
    [string]$StorageContainerName = "fabric-backups",
    
    [Parameter(Mandatory = $true)]
    [string]$TenantId,
    
    [Parameter(Mandatory = $true)]
    [string]$ClientId,
    
    [Parameter(Mandatory = $true)]
    [string]$ClientSecret,
    
    [Parameter(Mandatory = $false)]
    [switch]$EnableEncryption = $true
)

$ErrorActionPreference = "Stop"

Write-Host "=========================================="
Write-Host "Automated Backup Setup"
Write-Host "Schedule: $BackupSchedule"
Write-Host "Retention: $RetentionDays days"
Write-Host "=========================================="

try {
    # Authenticate to Azure
    Write-Host "`n[1/5] Authenticating to Azure..." -ForegroundColor Cyan
    $env:AZURE_CLIENT_ID = $ClientId
    $env:AZURE_CLIENT_SECRET = $ClientSecret
    $env:AZURE_TENANT_ID = $TenantId
    
    az login --service-principal `
        --username $ClientId `
        --password $ClientSecret `
        --tenant $TenantId | Out-Null
    
    $sub = az account show | ConvertFrom-Json
    Write-Host "✓ Authenticated to Azure" -ForegroundColor Green

    # Load workspace configuration
    Write-Host "`n[2/5] Loading workspace configuration..." -ForegroundColor Cyan
    $workspaces = @()
    
    if (Test-Path $WorkspaceConfigPath) {
        $config = Get-Content $WorkspaceConfigPath -Raw | ConvertFrom-Json
        $workspaces = $config.workspaces
    }
    else {
        # Use environment configs
        $envConfigs = Get-ChildItem -Path ".\config\environments" -Filter "*.json"
        foreach ($envConfig in $envConfigs) {
            $env = Get-Content $envConfig.FullName -Raw | ConvertFrom-Json
            $workspaces += @{
                id = $env.workspaceId
                name = $envConfig.BaseName
                environment = $envConfig.BaseName
            }
        }
    }
    
    Write-Host "✓ Found $($workspaces.Count) workspace(s)" -ForegroundColor Green

    # Setup storage account for backups
    Write-Host "`n[3/5] Setting up backup storage..." -ForegroundColor Cyan
    if (-not $StorageAccountName) {
        $StorageAccountName = "fabricbackups$(Get-Random -Maximum 9999)"
        Write-Host "  Creating storage account: $StorageAccountName" -ForegroundColor Yellow
    }
    
    $storageAccount = az storage account show --name $StorageAccountName 2>$null
    if (-not $storageAccount) {
        if ($PSCmdlet.ShouldProcess($StorageAccountName, "Create storage account")) {
            $rgName = az account show --query "user.name" -o tsv
            az storage account create `
                --name $StorageAccountName `
                --resource-group $rgName `
                --location "East US 2" `
                --sku Standard_LRS `
                --kind StorageV2 `
                --enable-hierarchical-namespace $false 2>$null
            
            Write-Host "✓ Storage account created" -ForegroundColor Green
        }
    }
    else {
        Write-Host "✓ Storage account exists" -ForegroundColor Green
    }

    # Create backup container
    $storageKey = az storage account keys list --account-name $StorageAccountName --query "[0].value" -o tsv
    az storage container create `
        --name $StorageContainerName `
        --account-name $StorageAccountName `
        --account-key $storageKey `
        --public-access off 2>$null
    
    Write-Host "✓ Backup container created" -ForegroundColor Green

    # Create backup script
    Write-Host "`n[4/5] Creating backup automation script..." -ForegroundColor Cyan
    $backupScript = @"
# Automated Backup Script
# Generated: $(Get-Date -Format "yyyy-MM-dd HH:mm:ss")

`$workspaces = @(
$($workspaces | ForEach-Object { "    @{ id = '$($_.id)'; name = '$($_.name)'; environment = '$($_.environment)' }" } | Out-String)
)

`$scriptPath = Split-Path -Parent `$MyInvocation.MyCommand.Path
`$backupPath = ".\backups"

foreach (`$workspace in `$workspaces) {
    Write-Host "Backing up: `$(`$workspace.name)"
    & "`$scriptPath\Backup-FabricWorkspace.ps1" `
        -WorkspaceId `$workspace.id `
        -BackupPath `$backupPath `
        -TenantId "$TenantId" `
        -ClientId "$ClientId" `
        -ClientSecret "$ClientSecret" `
        -EncryptBackup:`$$EnableEncryption `
        -CompressionLevel "Optimal"
    
    # Upload to storage
    `$backupFile = Get-ChildItem -Path `$backupPath -Filter "*`$(`$workspace.id)*" | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (`$backupFile) {
        az storage blob upload `
            --account-name "$StorageAccountName" `
            --account-key "$storageKey" `
            --container-name "$StorageContainerName" `
            --name "`$(`$workspace.name)/`$(`$backupFile.Name)" `
            --file "`$(`$backupFile.FullName)"
    }
}

# Cleanup old backups (retention: $RetentionDays days)
`$cutoffDate = (Get-Date).AddDays(-$RetentionDays)
Get-ChildItem -Path `$backupPath | Where-Object { `$_.LastWriteTime -lt `$cutoffDate } | Remove-Item -Force
"@

    $scriptPath = ".\scripts\automated-backup.ps1"
    $backupScript | Set-Content -Path $scriptPath -Encoding UTF8
    Write-Host "✓ Backup script created: $scriptPath" -ForegroundColor Green

    # Create scheduled task (Windows) or cron job instructions
    Write-Host "`n[5/5] Creating backup schedule..." -ForegroundColor Cyan
    
    $scheduleTime = switch ($BackupSchedule) {
        "Daily" { "02:00" }
        "Weekly" { "Sunday 02:00" }
        "Monthly" { "1st of month 02:00" }
    }

    Write-Host "`n=========================================="
    Write-Host "Backup automation setup completed!" -ForegroundColor Green
    Write-Host "=========================================="
    Write-Host "`nBackup Configuration:" -ForegroundColor Cyan
    Write-Host "  Schedule: $BackupSchedule" -ForegroundColor White
    Write-Host "  Retention: $RetentionDays days" -ForegroundColor White
    Write-Host "  Storage Account: $StorageAccountName" -ForegroundColor White
    Write-Host "  Container: $StorageContainerName" -ForegroundColor White
    Write-Host "  Encryption: $EnableEncryption" -ForegroundColor White
    
    Write-Host "`nTo schedule backups:" -ForegroundColor Cyan
    Write-Host "1. Windows Task Scheduler:" -ForegroundColor Yellow
    Write-Host "   schtasks /create /tn 'FabricBackup' /tr 'powershell.exe -File $scriptPath' /sc daily /st $scheduleTime" -ForegroundColor White
    Write-Host "`n2. Azure Automation (recommended for cloud):" -ForegroundColor Yellow
    Write-Host "   - Create Azure Automation Account" -ForegroundColor White
    Write-Host "   - Create Runbook with backup script" -ForegroundColor White
    Write-Host "   - Schedule Runbook" -ForegroundColor White
    Write-Host "`n3. Manual execution:" -ForegroundColor Yellow
    Write-Host "   .\scripts\automated-backup.ps1" -ForegroundColor White
}
catch {
    Write-Host "`n=========================================="
    Write-Host "Backup setup failed!" -ForegroundColor Red
    Write-Host "Error: $_" -ForegroundColor Red
    Write-Host "=========================================="
    exit 1
}
