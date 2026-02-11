<#
.SYNOPSIS
    Exports all assets from a Microsoft Fabric workspace.

.DESCRIPTION
    This script exports all Fabric assets from a workspace including:
    - Lakehouses
    - Data Pipelines
    - Notebooks
    - Semantic Models
    - Other Fabric objects

.PARAMETER WorkspaceId
    Source Fabric workspace ID

.PARAMETER OutputPath
    Path where exported assets will be saved

.PARAMETER TenantId
    Azure AD Tenant ID

.PARAMETER ClientId
    Service Principal Client ID

.PARAMETER ClientSecret
    Service Principal Client Secret

.EXAMPLE
    .\Export-FabricWorkspace.ps1 -WorkspaceId "workspace-guid" -OutputPath ".\exports" -TenantId "tenant-guid" -ClientId "client-guid" -ClientSecret "secret"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$WorkspaceId,
    
    [Parameter(Mandatory = $true)]
    [string]$OutputPath,
    
    [Parameter(Mandatory = $true)]
    [string]$TenantId,
    
    [Parameter(Mandatory = $true)]
    [string]$ClientId,
    
    [Parameter(Mandatory = $true)]
    [string]$ClientSecret
)

$ErrorActionPreference = "Stop"

# Import helper functions
$scriptPath = Split-Path -Parent $MyInvocation.MyCommand.Path
. "$scriptPath\Authenticate-Azure.ps1"

Write-Host "=========================================="
Write-Host "Fabric Workspace Export"
Write-Host "Workspace ID: $WorkspaceId"
Write-Host "Output Path: $OutputPath"
Write-Host "=========================================="

try {
    # Authenticate to Azure
    Write-Host "`n[1/4] Authenticating to Azure..." -ForegroundColor Cyan
    $accessToken = Get-AzureAccessToken -TenantId $TenantId -ClientId $ClientId -ClientSecret $ClientSecret
    Write-Host "✓ Authentication successful" -ForegroundColor Green

    # Prepare headers for API calls
    $headers = @{
        "Authorization" = "Bearer $accessToken"
        "Content-Type" = "application/json"
    }

    # Validate workspace exists
    Write-Host "`n[2/4] Validating workspace..." -ForegroundColor Cyan
    $workspaceUrl = "https://api.fabric.microsoft.com/v1/workspaces/$WorkspaceId"
    try {
        $workspace = Invoke-RestMethod -Uri $workspaceUrl -Method Get -Headers $headers
        Write-Host "✓ Workspace validated: $($workspace.displayName)" -ForegroundColor Green
    }
    catch {
        throw "Failed to access workspace: $_"
    }

    # Create output directories
    $outputDirs = @("lakehouses", "pipelines", "notebooks", "semanticmodels", "reports", "other")
    foreach ($dir in $outputDirs) {
        $fullPath = Join-Path $OutputPath $dir
        New-Item -ItemType Directory -Path $fullPath -Force | Out-Null
    }

    # Get all items from workspace
    Write-Host "`n[3/4] Retrieving workspace items..." -ForegroundColor Cyan
    $itemsUrl = "$workspaceUrl/items"
    $allItems = @()
    $continuationToken = $null
    
    do {
        $requestUrl = $itemsUrl
        if ($continuationToken) {
            $requestUrl += "?continuationToken=$continuationToken"
        }
        
        $response = Invoke-RestMethod -Uri $requestUrl -Method Get -Headers $headers
        $allItems += $response.value
        $continuationToken = $response.continuationToken
    } while ($continuationToken)
    
    Write-Host "✓ Found $($allItems.Count) items" -ForegroundColor Green

    # Export each item
    Write-Host "`n[4/4] Exporting items..." -ForegroundColor Cyan
    $exportedCount = 0
    
    foreach ($item in $allItems) {
        $itemType = $item.type
        $itemName = $item.displayName
        $itemId = $item.id
        
        Write-Host "  Exporting: $itemName ($itemType)" -ForegroundColor Yellow
        
        try {
            # Get item details
            $itemUrl = "$workspaceUrl/items/$itemId"
            $itemDetails = Invoke-RestMethod -Uri $itemUrl -Method Get -Headers $headers
            
            # Determine output directory based on item type
            $outputDir = switch ($itemType) {
                "Lakehouse" { "lakehouses" }
                "Pipeline" { "pipelines" }
                "Notebook" { "notebooks" }
                "SemanticModel" { "semanticmodels" }
                "Report" { "reports" }
                default { "other" }
            }
            
            $itemPath = Join-Path $OutputPath $outputDir
            $fileName = "$itemName.json"
            $filePath = Join-Path $itemPath $fileName
            
            # Sanitize filename
            $fileName = $fileName -replace '[<>:"/\\|?*]', '_'
            $filePath = Join-Path $itemPath $fileName
            
            # Export item metadata
            $exportData = @{
                id = $itemId
                name = $itemName
                type = $itemType
                description = $itemDetails.description
                createdDateTime = $itemDetails.createdDateTime
                lastModifiedDateTime = $itemDetails.lastModifiedDateTime
                definition = $itemDetails.definition
            }
            
            $exportData | ConvertTo-Json -Depth 10 | Set-Content -Path $filePath -Encoding UTF8
            
            # For notebooks, try to export the actual notebook content
            if ($itemType -eq "Notebook") {
                try {
                    $notebookContentUrl = "$workspaceUrl/items/$itemId/definition"
                    $notebookContent = Invoke-RestMethod -Uri $notebookContentUrl -Method Get -Headers $headers
                    
                    $notebookFilePath = Join-Path $itemPath "$itemName.ipynb"
                    $notebookContent | ConvertTo-Json -Depth 20 | Set-Content -Path $notebookFilePath -Encoding UTF8
                }
                catch {
                    Write-Warning "    Could not export notebook content: $_"
                }
            }
            
            $exportedCount++
            Write-Host "    ✓ Exported to $filePath" -ForegroundColor Green
        }
        catch {
            Write-Warning "    Failed to export $itemName : $_"
        }
    }

    # Create manifest file
    $manifest = @{
        workspaceId = $WorkspaceId
        workspaceName = $workspace.displayName
        exportDate = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        itemCount = $exportedCount
        items = $allItems | Select-Object id, displayName, type, createdDateTime, lastModifiedDateTime
    }
    
    $manifestPath = Join-Path $OutputPath "manifest.json"
    $manifest | ConvertTo-Json -Depth 10 | Set-Content -Path $manifestPath -Encoding UTF8

    Write-Host "`n=========================================="
    Write-Host "Export completed successfully!" -ForegroundColor Green
    Write-Host "Exported $exportedCount items" -ForegroundColor Green
    Write-Host "Manifest: $manifestPath" -ForegroundColor Green
    Write-Host "=========================================="
}
catch {
    Write-Host "`n=========================================="
    Write-Host "Export failed!" -ForegroundColor Red
    Write-Host "Error: $_" -ForegroundColor Red
    Write-Host "=========================================="
    exit 1
}
