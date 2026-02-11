<#
.SYNOPSIS
    Imports Fabric assets into a target workspace.

.DESCRIPTION
    This script imports previously exported Fabric assets into a target workspace.
    It handles parameter replacement and asset creation/updates.

.PARAMETER WorkspaceId
    Target Fabric workspace ID

.PARAMETER SourcePath
    Path to exported assets directory

.PARAMETER TenantId
    Azure AD Tenant ID

.PARAMETER ClientId
    Service Principal Client ID

.PARAMETER ClientSecret
    Service Principal Client Secret

.PARAMETER ConfigPath
    Path to environment configuration JSON file for parameter replacement

.EXAMPLE
    .\Import-FabricAssets.ps1 -WorkspaceId "workspace-guid" -SourcePath ".\exports" -TenantId "tenant-guid" -ClientId "client-guid" -ClientSecret "secret" -ConfigPath ".\config\dev.json"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$WorkspaceId,
    
    [Parameter(Mandatory = $true)]
    [string]$SourcePath,
    
    [Parameter(Mandatory = $true)]
    [string]$TenantId,
    
    [Parameter(Mandatory = $true)]
    [string]$ClientId,
    
    [Parameter(Mandatory = $true)]
    [string]$ClientSecret,
    
    [Parameter(Mandatory = $false)]
    [string]$ConfigPath
)

$ErrorActionPreference = "Stop"

# Import helper functions
$scriptPath = Split-Path -Parent $MyInvocation.MyCommand.Path
. "$scriptPath\Authenticate-Azure.ps1"

Write-Host "=========================================="
Write-Host "Fabric Asset Import"
Write-Host "Workspace ID: $WorkspaceId"
Write-Host "Source Path: $SourcePath"
Write-Host "=========================================="

try {
    # Validate source path
    if (-not (Test-Path $SourcePath)) {
        throw "Source path does not exist: $SourcePath"
    }

    # Load manifest if exists
    $manifestPath = Join-Path $SourcePath "manifest.json"
    $manifest = $null
    if (Test-Path $manifestPath) {
        $manifest = Get-Content $manifestPath -Raw | ConvertFrom-Json
        Write-Host "Loaded manifest: $($manifest.itemCount) items" -ForegroundColor Cyan
    }

    # Load configuration for parameter replacement
    $config = $null
    if ($ConfigPath -and (Test-Path $ConfigPath)) {
        $config = Get-Content $ConfigPath -Raw | ConvertFrom-Json
        Write-Host "Loaded configuration for parameter replacement" -ForegroundColor Cyan
    }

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
    Write-Host "`n[2/5] Validating target workspace..." -ForegroundColor Cyan
    $workspaceUrl = "https://api.fabric.microsoft.com/v1/workspaces/$WorkspaceId"
    try {
        $workspace = Invoke-RestMethod -Uri $workspaceUrl -Method Get -Headers $headers
        Write-Host "✓ Workspace validated: $($workspace.displayName)" -ForegroundColor Green
    }
    catch {
        throw "Failed to access workspace: $_"
    }

    # Import items by type
    $importedCount = 0
    $failedCount = 0

    # Import Lakehouses
    Write-Host "`n[3/5] Importing Lakehouses..." -ForegroundColor Cyan
    $lakehousePath = Join-Path $SourcePath "lakehouses"
    if (Test-Path $lakehousePath) {
        $lakehouses = Get-ChildItem -Path $lakehousePath -Filter "*.json"
        foreach ($lakehouse in $lakehouses) {
            $lakehouseData = Get-Content $lakehouse.FullName -Raw | ConvertFrom-Json
            Write-Host "  Importing: $($lakehouseData.name)" -ForegroundColor Yellow
            
            try {
                # Check if exists
                $existingItems = Invoke-RestMethod -Uri "$workspaceUrl/items?type=Lakehouse" -Method Get -Headers $headers
                $existing = $existingItems.value | Where-Object { $_.displayName -eq $lakehouseData.name }
                
                if ($existing) {
                    Write-Host "    Lakehouse already exists, skipping..." -ForegroundColor Gray
                }
                else {
                    $createBody = @{
                        displayName = $lakehouseData.name
                        type = "Lakehouse"
                    } | ConvertTo-Json
                    
                    $newItem = Invoke-RestMethod -Uri "$workspaceUrl/items" -Method Post -Headers $headers -Body $createBody
                    Write-Host "    ✓ Created: $($newItem.id)" -ForegroundColor Green
                    $importedCount++
                }
            }
            catch {
                Write-Warning "    Failed to import: $_"
                $failedCount++
            }
        }
    }

    # Import Pipelines
    Write-Host "`n[4/5] Importing Data Pipelines..." -ForegroundColor Cyan
    $pipelinePath = Join-Path $SourcePath "pipelines"
    if (Test-Path $pipelinePath) {
        $pipelines = Get-ChildItem -Path $pipelinePath -Filter "*.json"
        foreach ($pipeline in $pipelines) {
            $pipelineData = Get-Content $pipeline.FullName -Raw | ConvertFrom-Json
            Write-Host "  Importing: $($pipelineData.name)" -ForegroundColor Yellow
            
            try {
                # Apply parameter replacement
                $definition = $pipelineData.definition
                if ($config -and $config.parameters) {
                    foreach ($param in $config.parameters.PSObject.Properties) {
                        $definition = $definition -replace "\{$($param.Name)\}", $param.Value
                    }
                }
                
                # Check if exists
                $existingItems = Invoke-RestMethod -Uri "$workspaceUrl/items?type=Pipeline" -Method Get -Headers $headers
                $existing = $existingItems.value | Where-Object { $_.displayName -eq $pipelineData.name }
                
                if ($existing) {
                    Write-Host "    Pipeline already exists, skipping..." -ForegroundColor Gray
                }
                else {
                    $createBody = @{
                        displayName = $pipelineData.name
                        type = "Pipeline"
                        definition = $definition
                    } | ConvertTo-Json -Depth 10
                    
                    $newItem = Invoke-RestMethod -Uri "$workspaceUrl/items" -Method Post -Headers $headers -Body $createBody
                    Write-Host "    ✓ Created: $($newItem.id)" -ForegroundColor Green
                    $importedCount++
                }
            }
            catch {
                Write-Warning "    Failed to import: $_"
                $failedCount++
            }
        }
    }

    # Import Notebooks
    Write-Host "`n[5/5] Importing Notebooks..." -ForegroundColor Cyan
    $notebookPath = Join-Path $SourcePath "notebooks"
    if (Test-Path $notebookPath) {
        $notebooks = Get-ChildItem -Path $notebookPath -Filter "*.ipynb"
        foreach ($notebook in $notebooks) {
            $notebookName = [System.IO.Path]::GetFileNameWithoutExtension($notebook.Name)
            Write-Host "  Importing: $notebookName" -ForegroundColor Yellow
            
            try {
                $notebookContent = Get-Content $notebook.FullName -Raw
                
                # Check if exists
                $existingItems = Invoke-RestMethod -Uri "$workspaceUrl/items?type=Notebook" -Method Get -Headers $headers
                $existing = $existingItems.value | Where-Object { $_.displayName -eq $notebookName }
                
                if ($existing) {
                    Write-Host "    Notebook already exists, skipping..." -ForegroundColor Gray
                }
                else {
                    $createBody = @{
                        displayName = $notebookName
                        type = "Notebook"
                        definition = @{
                            format = "ipynb"
                            parts = @(
                                @{
                                    path = "notebook-content"
                                    payload = $notebookContent
                                    payloadType = "inline"
                                }
                            )
                        }
                    } | ConvertTo-Json -Depth 20
                    
                    $newItem = Invoke-RestMethod -Uri "$workspaceUrl/items" -Method Post -Headers $headers -Body $createBody
                    Write-Host "    ✓ Created: $($newItem.id)" -ForegroundColor Green
                    $importedCount++
                }
            }
            catch {
                Write-Warning "    Failed to import: $_"
                $failedCount++
            }
        }
    }

    Write-Host "`n=========================================="
    Write-Host "Import completed!" -ForegroundColor Green
    Write-Host "Imported: $importedCount items" -ForegroundColor Green
    if ($failedCount -gt 0) {
        Write-Host "Failed: $failedCount items" -ForegroundColor Yellow
    }
    Write-Host "=========================================="
}
catch {
    Write-Host "`n=========================================="
    Write-Host "Import failed!" -ForegroundColor Red
    Write-Host "Error: $_" -ForegroundColor Red
    Write-Host "=========================================="
    exit 1
}
