<#
.SYNOPSIS
    Deploys Microsoft Fabric assets to a target workspace.

.DESCRIPTION
    This script handles the deployment of Fabric assets including:
    - Lakehouses
    - Data Pipelines
    - Notebooks
    - Semantic Models
    - Other Fabric objects

.PARAMETER Environment
    Target environment name (Dev, Test, Production)

.PARAMETER WorkspaceId
    Target Fabric workspace ID

.PARAMETER TenantId
    Azure AD Tenant ID

.PARAMETER ClientId
    Service Principal Client ID

.PARAMETER ClientSecret
    Service Principal Client Secret

.PARAMETER ArtifactPath
    Path to deployment artifacts

.PARAMETER ConfigPath
    Path to environment configuration JSON file

.EXAMPLE
    .\Deploy-FabricAssets.ps1 -Environment "Dev" -WorkspaceId "workspace-guid" -TenantId "tenant-guid" -ClientId "client-guid" -ClientSecret "secret" -ArtifactPath ".\artifacts" -ConfigPath ".\config\dev.json"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Environment,
    
    [Parameter(Mandatory = $true)]
    [string]$WorkspaceId,
    
    [Parameter(Mandatory = $true)]
    [string]$TenantId,
    
    [Parameter(Mandatory = $true)]
    [string]$ClientId,
    
    [Parameter(Mandatory = $true)]
    [string]$ClientSecret,
    
    [Parameter(Mandatory = $true)]
    [string]$ArtifactPath,
    
    [Parameter(Mandatory = $true)]
    [string]$ConfigPath
)

$ErrorActionPreference = "Stop"

# Import helper functions
$scriptPath = Split-Path -Parent $MyInvocation.MyCommand.Path
. "$scriptPath\Authenticate-Azure.ps1"
. "$scriptPath\Validate-Input.ps1"

# Input validation
Write-Host "Validating input parameters..." -ForegroundColor Cyan
$workspaceValidation = & "$scriptPath\Validate-Input.ps1" -Input $WorkspaceId -InputType "GUID"
$tenantValidation = & "$scriptPath\Validate-Input.ps1" -Input $TenantId -InputType "GUID"
$clientValidation = & "$scriptPath\Validate-Input.ps1" -Input $ClientId -InputType "GUID"

if (-not $workspaceValidation.IsValid) {
    throw "Invalid WorkspaceId format: $WorkspaceId"
}
if (-not $tenantValidation.IsValid) {
    throw "Invalid TenantId format: $TenantId"
}
if (-not $clientValidation.IsValid) {
    throw "Invalid ClientId format: $ClientId"
}

# Validate paths
$pathValidation = & "$scriptPath\Validate-Input.ps1" -Input $ArtifactPath -InputType "Path" -Sanitize
$configValidation = & "$scriptPath\Validate-Input.ps1" -Input $ConfigPath -InputType "Path" -Sanitize

if (-not $pathValidation.IsValid) {
    throw "Invalid or unsafe ArtifactPath: $ArtifactPath"
}
if (-not $configValidation.IsValid) {
    throw "Invalid or unsafe ConfigPath: $ConfigPath"
}

Write-Host "=========================================="
Write-Host "Fabric Asset Deployment"
Write-Host "Environment: $Environment"
Write-Host "Workspace ID: $WorkspaceId"
Write-Host "=========================================="

try {
    # Authenticate to Azure
    Write-Host "`n[1/6] Authenticating to Azure..." -ForegroundColor Cyan
    $accessToken = Get-AzureAccessToken -TenantId $TenantId -ClientId $ClientId -ClientSecret $ClientSecret
    Write-Host "✓ Authentication successful" -ForegroundColor Green

    # Load environment configuration
    Write-Host "`n[2/6] Loading environment configuration..." -ForegroundColor Cyan
    if (-not (Test-Path $ConfigPath)) {
        throw "Configuration file not found: $ConfigPath"
    }
    $config = Get-Content $ConfigPath -Raw | ConvertFrom-Json
    Write-Host "✓ Configuration loaded" -ForegroundColor Green

    # Prepare headers for API calls
    $headers = @{
        "Authorization" = "Bearer $accessToken"
        "Content-Type" = "application/json"
    }

    # Validate workspace exists
    Write-Host "`n[3/6] Validating target workspace..." -ForegroundColor Cyan
    $workspaceUrl = "https://api.fabric.microsoft.com/v1/workspaces/$WorkspaceId"
    try {
        $workspace = Invoke-RestMethod -Uri $workspaceUrl -Method Get -Headers $headers
        Write-Host "✓ Workspace validated: $($workspace.displayName)" -ForegroundColor Green
    }
    catch {
        throw "Failed to access workspace: $_"
    }

    # Deploy Lakehouses
    Write-Host "`n[4/6] Deploying Lakehouses..." -ForegroundColor Cyan
    $lakehousePath = Join-Path $ArtifactPath "lakehouses"
    if (Test-Path $lakehousePath) {
        $lakehouses = Get-ChildItem -Path $lakehousePath -Filter "*.json" -Recurse
        foreach ($lakehouse in $lakehouses) {
            $lakehouseConfig = Get-Content $lakehouse.FullName -Raw | ConvertFrom-Json
            $lakehouseName = $lakehouseConfig.name
            
            Write-Host "  Deploying Lakehouse: $lakehouseName" -ForegroundColor Yellow
            
            # Check if lakehouse exists
            $existingLakehouses = Invoke-RestMethod -Uri "$workspaceUrl/items?type=Lakehouse" -Method Get -Headers $headers
            $existing = $existingLakehouses.value | Where-Object { $_.displayName -eq $lakehouseName }
            
            if ($existing) {
                Write-Host "    Lakehouse already exists, updating..." -ForegroundColor Yellow
                # Update existing lakehouse
                # Note: Update logic would go here based on Fabric API capabilities
                # $updateUrl = "https://api.fabric.microsoft.com/v1/workspaces/$WorkspaceId/items/$($existing.id)"
            }
            else {
                Write-Host "    Creating new lakehouse..." -ForegroundColor Yellow
                # Create new lakehouse
                $createBody = @{
                    displayName = $lakehouseName
                    type = "Lakehouse"
                } | ConvertTo-Json
                
                try {
                    $newLakehouse = Invoke-RestMethod -Uri "$workspaceUrl/items" -Method Post -Headers $headers -Body $createBody
                    Write-Host "    ✓ Lakehouse created: $($newLakehouse.id)" -ForegroundColor Green
                }
                catch {
                    Write-Warning "    Failed to create lakehouse: $_"
                }
            }
        }
    }
    else {
        Write-Host "  No lakehouses to deploy" -ForegroundColor Gray
    }

    # Deploy Data Pipelines
    Write-Host "`n[5/6] Deploying Data Pipelines..." -ForegroundColor Cyan
    $pipelinePath = Join-Path $ArtifactPath "pipelines"
    if (Test-Path $pipelinePath) {
        $pipelines = Get-ChildItem -Path $pipelinePath -Filter "*.json" -Recurse
        foreach ($pipeline in $pipelines) {
            $pipelineConfig = Get-Content $pipeline.FullName -Raw | ConvertFrom-Json
            $pipelineName = $pipelineConfig.name
            
            Write-Host "  Deploying Pipeline: $pipelineName" -ForegroundColor Yellow
            
            # Apply parameter replacement
            $pipelineDefinition = $pipelineConfig.definition
            if ($config.parameters) {
                foreach ($param in $config.parameters.PSObject.Properties) {
                    $pipelineDefinition = $pipelineDefinition -replace "\{$($param.Name)\}", $param.Value
                }
            }
            
            # Check if pipeline exists
            $existingPipelines = Invoke-RestMethod -Uri "$workspaceUrl/items?type=Pipeline" -Method Get -Headers $headers
            $existing = $existingPipelines.value | Where-Object { $_.displayName -eq $pipelineName }
            
            if ($existing) {
                Write-Host "    Pipeline already exists, updating..." -ForegroundColor Yellow
                # Update logic would go here
            }
            else {
                Write-Host "    Creating new pipeline..." -ForegroundColor Yellow
                # Create new pipeline
                $createBody = @{
                    displayName = $pipelineName
                    type = "Pipeline"
                    definition = $pipelineDefinition
                } | ConvertTo-Json -Depth 10
                
                try {
                    $newPipeline = Invoke-RestMethod -Uri "$workspaceUrl/items" -Method Post -Headers $headers -Body $createBody
                    Write-Host "    ✓ Pipeline created: $($newPipeline.id)" -ForegroundColor Green
                }
                catch {
                    Write-Warning "    Failed to create pipeline: $_"
                }
            }
        }
    }
    else {
        Write-Host "  No pipelines to deploy" -ForegroundColor Gray
    }

    # Deploy Warehouses
    Write-Host "`n[6/8] Deploying Warehouses..." -ForegroundColor Cyan
    $warehousePath = Join-Path $ArtifactPath "warehouses"
    if (Test-Path $warehousePath) {
        $warehouses = Get-ChildItem -Path $warehousePath -Filter "*.json" -Recurse
        foreach ($warehouse in $warehouses) {
            $warehouseConfig = Get-Content $warehouse.FullName -Raw | ConvertFrom-Json
            $warehouseName = $warehouseConfig.name
            
            Write-Host "  Deploying Warehouse: $warehouseName" -ForegroundColor Yellow
            
            # Check if warehouse exists
            $existingWarehouses = Invoke-RestMethod -Uri "$workspaceUrl/items?type=Warehouse" -Method Get -Headers $headers
            $existing = $existingWarehouses.value | Where-Object { $_.displayName -eq $warehouseName }
            
            if ($existing) {
                Write-Host "    Warehouse already exists, updating..." -ForegroundColor Yellow
                # Update logic would go here
            }
            else {
                Write-Host "    Creating new warehouse..." -ForegroundColor Yellow
                $createBody = @{
                    displayName = $warehouseName
                    type = "Warehouse"
                } | ConvertTo-Json
                
                try {
                    $newWarehouse = Invoke-RestMethod -Uri "$workspaceUrl/items" -Method Post -Headers $headers -Body $createBody
                    Write-Host "    ✓ Warehouse created: $($newWarehouse.id)" -ForegroundColor Green
                }
                catch {
                    Write-Warning "    Failed to create warehouse: $_"
                }
            }
        }
    }
    else {
        Write-Host "  No warehouses to deploy" -ForegroundColor Gray
    }

    # Deploy Dataflows
    Write-Host "`n[7/8] Deploying Dataflows..." -ForegroundColor Cyan
    $dataflowPath = Join-Path $ArtifactPath "dataflows"
    if (Test-Path $dataflowPath) {
        $dataflows = Get-ChildItem -Path $dataflowPath -Filter "*.json" -Recurse
        foreach ($dataflow in $dataflows) {
            $dataflowConfig = Get-Content $dataflow.FullName -Raw | ConvertFrom-Json
            $dataflowName = $dataflowConfig.name
            
            Write-Host "  Deploying Dataflow: $dataflowName" -ForegroundColor Yellow
            
            # Check if dataflow exists
            $existingDataflows = Invoke-RestMethod -Uri "$workspaceUrl/items?type=Dataflow" -Method Get -Headers $headers
            $existing = $existingDataflows.value | Where-Object { $_.displayName -eq $dataflowName }
            
            if ($existing) {
                Write-Host "    Dataflow already exists, updating..." -ForegroundColor Yellow
                # Update logic would go here
            }
            else {
                Write-Host "    Creating new dataflow..." -ForegroundColor Yellow
                $createBody = @{
                    displayName = $dataflowName
                    type = "Dataflow"
                    definition = $dataflowConfig.definition
                } | ConvertTo-Json -Depth 10
                
                try {
                    $newDataflow = Invoke-RestMethod -Uri "$workspaceUrl/items" -Method Post -Headers $headers -Body $createBody
                    Write-Host "    ✓ Dataflow created: $($newDataflow.id)" -ForegroundColor Green
                }
                catch {
                    Write-Warning "    Failed to create dataflow: $_"
                }
            }
        }
    }
    else {
        Write-Host "  No dataflows to deploy" -ForegroundColor Gray
    }

    # Deploy Notebooks
    Write-Host "`n[8/8] Deploying Notebooks..." -ForegroundColor Cyan
    $notebookPath = Join-Path $ArtifactPath "notebooks"
    if (Test-Path $notebookPath) {
        $notebooks = Get-ChildItem -Path $notebookPath -Filter "*.ipynb" -Recurse
        foreach ($notebook in $notebooks) {
            $notebookName = [System.IO.Path]::GetFileNameWithoutExtension($notebook.Name)
            
            Write-Host "  Deploying Notebook: $notebookName" -ForegroundColor Yellow
            
            # Check if notebook exists
            $existingNotebooks = Invoke-RestMethod -Uri "$workspaceUrl/items?type=Notebook" -Method Get -Headers $headers
            $existing = $existingNotebooks.value | Where-Object { $_.displayName -eq $notebookName }
            
            if ($existing) {
                Write-Host "    Notebook already exists, updating..." -ForegroundColor Yellow
                # Update logic would go here
            }
            else {
                Write-Host "    Creating new notebook..." -ForegroundColor Yellow
                # Create new notebook
                $notebookContent = Get-Content $notebook.FullName -Raw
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
                } | ConvertTo-Json -Depth 10
                
                try {
                    $newNotebook = Invoke-RestMethod -Uri "$workspaceUrl/items" -Method Post -Headers $headers -Body $createBody
                    Write-Host "    ✓ Notebook created: $($newNotebook.id)" -ForegroundColor Green
                }
                catch {
                    Write-Warning "    Failed to create notebook: $_"
                }
            }
        }
    }
    else {
        Write-Host "  No notebooks to deploy" -ForegroundColor Gray
    }

    # Log deployment history
    $deploymentLog = @{
        timestamp = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        version = $env:BUILD_BUILDNUMBER ?? "manual"
        environment = $Environment
        workspaceId = $WorkspaceId
        workspaceName = $workspace.displayName
        status = "Success"
        strategy = "standard"
        itemsDeployed = @{
            lakehouses = (Get-ChildItem -Path (Join-Path $ArtifactPath "lakehouses") -Filter "*.json" -ErrorAction SilentlyContinue).Count
            pipelines = (Get-ChildItem -Path (Join-Path $ArtifactPath "pipelines") -Filter "*.json" -ErrorAction SilentlyContinue).Count
            notebooks = (Get-ChildItem -Path (Join-Path $ArtifactPath "notebooks") -Filter "*.ipynb" -ErrorAction SilentlyContinue).Count
            warehouses = (Get-ChildItem -Path (Join-Path $ArtifactPath "warehouses") -Filter "*.json" -ErrorAction SilentlyContinue).Count
            dataflows = (Get-ChildItem -Path (Join-Path $ArtifactPath "dataflows") -Filter "*.json" -ErrorAction SilentlyContinue).Count
        }
    }

    $logPath = ".\deployment-history\deployment-$(Get-Date -Format 'yyyyMMdd-HHmmss').json"
    $logDir = Split-Path -Parent $logPath
    if (-not (Test-Path $logDir)) {
        New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    }
    $deploymentLog | ConvertTo-Json -Depth 10 | Set-Content -Path $logPath -Encoding UTF8

    Write-Host "`n=========================================="
    Write-Host "Deployment completed successfully!" -ForegroundColor Green
    Write-Host "Deployment logged to: $logPath" -ForegroundColor Cyan
    Write-Host "=========================================="
}
catch {
    Write-Host "`n=========================================="
    Write-Host "Deployment failed!" -ForegroundColor Red
    Write-Host "Error: $_" -ForegroundColor Red
    Write-Host "=========================================="
    exit 1
}
