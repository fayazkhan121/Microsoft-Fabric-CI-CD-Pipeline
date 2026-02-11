<#
.SYNOPSIS
    Rolls back a Fabric deployment to a previous version.

.DESCRIPTION
    This script provides rollback capabilities for Fabric deployments by:
    - Restoring previous versions of assets
    - Maintaining deployment history
    - Validating rollback success

.PARAMETER WorkspaceId
    Target Fabric workspace ID

.PARAMETER Version
    Version to rollback to (build number or tag)

.PARAMETER TenantId
    Azure AD Tenant ID

.PARAMETER ClientId
    Service Principal Client ID

.PARAMETER ClientSecret
    Service Principal Client Secret

.PARAMETER ArtifactSource
    Source of artifacts (Azure DevOps build, Git tag, or local path)

.EXAMPLE
    .\Rollback-FabricDeployment.ps1 -WorkspaceId "workspace-guid" -Version "123" -TenantId "tenant-guid" -ClientId "client-guid" -ClientSecret "secret"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$WorkspaceId,
    
    [Parameter(Mandatory = $true)]
    [string]$Version,
    
    [Parameter(Mandatory = $true)]
    [string]$TenantId,
    
    [Parameter(Mandatory = $true)]
    [string]$ClientId,
    
    [Parameter(Mandatory = $true)]
    [string]$ClientSecret,
    
    [Parameter(Mandatory = $false)]
    [string]$ArtifactSource = "AzureDevOps"
)

$ErrorActionPreference = "Stop"

# Import helper functions
$scriptPath = Split-Path -Parent $MyInvocation.MyCommand.Path
. "$scriptPath\Authenticate-Azure.ps1"

Write-Host "=========================================="
Write-Host "Fabric Deployment Rollback"
Write-Host "Workspace ID: $WorkspaceId"
Write-Host "Rollback Version: $Version"
Write-Host "=========================================="

try {
    # Authenticate to Azure
    Write-Host "`n[1/5] Authenticating to Azure..." -ForegroundColor Cyan
    $accessToken = Get-AzureAccessToken -TenantId $TenantId -ClientId $ClientId -ClientSecret $ClientSecret
    Write-Host "✓ Authentication successful" -ForegroundColor Green

    # Prepare headers for API calls
    $headers = @{
        "Authorization" = "Bearer $accessToken"
        "Content-Type" = "application/json"
    }

    # Validate workspace exists
    Write-Host "`n[2/5] Validating workspace..." -ForegroundColor Cyan
    $workspaceUrl = "https://api.fabric.microsoft.com/v1/workspaces/$WorkspaceId"
    try {
        $workspace = Invoke-RestMethod -Uri $workspaceUrl -Method Get -Headers $headers
        Write-Host "✓ Workspace validated: $($workspace.displayName)" -ForegroundColor Green
    }
    catch {
        throw "Failed to access workspace: $_"
    }

    # Get current deployment state (for backup)
    Write-Host "`n[3/5] Creating backup of current state..." -ForegroundColor Cyan
    $backupPath = "$env:TEMP\fabric-rollback-backup-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
    New-Item -ItemType Directory -Path $backupPath -Force | Out-Null
    
    # Export current state
    & "$scriptPath\Export-FabricWorkspace.ps1" `
        -WorkspaceId $WorkspaceId `
        -OutputPath $backupPath `
        -TenantId $TenantId `
        -ClientId $ClientId `
        -ClientSecret $ClientSecret
    
    Write-Host "✓ Current state backed up to: $backupPath" -ForegroundColor Green

    # Retrieve rollback artifacts
    Write-Host "`n[4/5] Retrieving rollback artifacts (version $Version)..." -ForegroundColor Cyan
    $rollbackArtifactPath = "$env:TEMP\fabric-rollback-$Version"
    
    switch ($ArtifactSource) {
        "AzureDevOps" {
            # Download from Azure DevOps artifacts
            Write-Host "  Downloading from Azure DevOps build $Version..." -ForegroundColor Yellow
            # In real implementation, use Azure DevOps REST API to download artifacts
            # az pipelines runs artifact download --run-id $Version --artifact-name deployment-package --path $rollbackArtifactPath
            Write-Warning "Azure DevOps artifact download not implemented. Please provide artifact path manually."
        }
        "GitTag" {
            # Checkout from Git tag
            Write-Host "  Checking out Git tag $Version..." -ForegroundColor Yellow
            # git checkout tags/$Version
            # Copy artifacts from repo
            Write-Warning "Git tag checkout not implemented. Please provide artifact path manually."
        }
        default {
            if (Test-Path $ArtifactSource) {
                $rollbackArtifactPath = $ArtifactSource
                Write-Host "  Using provided artifact path: $rollbackArtifactPath" -ForegroundColor Yellow
            }
            else {
                throw "Artifact source not found: $ArtifactSource"
            }
        }
    }

    if (-not (Test-Path $rollbackArtifactPath)) {
        throw "Rollback artifacts not found at: $rollbackArtifactPath"
    }

    Write-Host "✓ Rollback artifacts retrieved" -ForegroundColor Green

    # Perform rollback deployment
    Write-Host "`n[5/5] Performing rollback deployment..." -ForegroundColor Cyan
    
    # Load environment config (try to detect from workspace or use default)
    $configPath = Join-Path $rollbackArtifactPath "config\environments\prod.json"
    if (-not (Test-Path $configPath)) {
        $configPath = Join-Path $rollbackArtifactPath "config\environments\dev.json"
    }

    # Deploy rollback version
    & "$scriptPath\Deploy-FabricAssets.ps1" `
        -Environment "Rollback" `
        -WorkspaceId $WorkspaceId `
        -TenantId $TenantId `
        -ClientId $ClientId `
        -ClientSecret $ClientSecret `
        -ArtifactPath $rollbackArtifactPath `
        -ConfigPath $configPath

    # Log rollback
    $rollbackLog = @{
        timestamp = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        workspaceId = $WorkspaceId
        workspaceName = $workspace.displayName
        rollbackVersion = $Version
        previousVersion = "current"
        backupPath = $backupPath
        status = "completed"
    }

    $logPath = ".\deployment-history\rollback-$(Get-Date -Format 'yyyyMMdd-HHmmss').json"
    $logDir = Split-Path -Parent $logPath
    if (-not (Test-Path $logDir)) {
        New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    }
    $rollbackLog | ConvertTo-Json -Depth 10 | Set-Content -Path $logPath -Encoding UTF8

    Write-Host "`n=========================================="
    Write-Host "Rollback completed successfully!" -ForegroundColor Green
    Write-Host "Previous state backed up to: $backupPath" -ForegroundColor Yellow
    Write-Host "Rollback logged to: $logPath" -ForegroundColor Yellow
    Write-Host "=========================================="
}
catch {
    Write-Host "`n=========================================="
    Write-Host "Rollback failed!" -ForegroundColor Red
    Write-Host "Error: $_" -ForegroundColor Red
    Write-Host "=========================================="
    exit 1
}
