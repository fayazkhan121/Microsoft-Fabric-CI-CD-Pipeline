<#
.SYNOPSIS
    Retrieves information about Fabric workspaces.

.DESCRIPTION
    This script lists all Fabric workspaces and their details including:
    - Workspace ID
    - Display Name
    - Capacity ID
    - State
    - Item counts

.PARAMETER TenantId
    Azure AD Tenant ID

.PARAMETER ClientId
    Service Principal Client ID

.PARAMETER ClientSecret
    Service Principal Client Secret

.PARAMETER WorkspaceId
    Optional: Specific workspace ID to get details for

.EXAMPLE
    .\Get-FabricWorkspaceInfo.ps1 -TenantId "tenant-guid" -ClientId "client-guid" -ClientSecret "secret"
    
.EXAMPLE
    .\Get-FabricWorkspaceInfo.ps1 -TenantId "tenant-guid" -ClientId "client-guid" -ClientSecret "secret" -WorkspaceId "workspace-guid"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$TenantId,
    
    [Parameter(Mandatory = $true)]
    [string]$ClientId,
    
    [Parameter(Mandatory = $true)]
    [string]$ClientSecret,
    
    [Parameter(Mandatory = $false)]
    [string]$WorkspaceId
)

$ErrorActionPreference = "Stop"

# Import helper functions
$scriptPath = Split-Path -Parent $MyInvocation.MyCommand.Path
. "$scriptPath\Authenticate-Azure.ps1"

Write-Host "=========================================="
Write-Host "Fabric Workspace Information"
Write-Host "=========================================="

try {
    # Authenticate to Azure
    Write-Host "`nAuthenticating to Azure..." -ForegroundColor Cyan
    $accessToken = Get-AzureAccessToken -TenantId $TenantId -ClientId $ClientId -ClientSecret $ClientSecret
    Write-Host "✓ Authentication successful" -ForegroundColor Green

    # Prepare headers for API calls
    $headers = @{
        "Authorization" = "Bearer $accessToken"
        "Content-Type" = "application/json"
    }

    if ($WorkspaceId) {
        # Get specific workspace
        Write-Host "`nRetrieving workspace details..." -ForegroundColor Cyan
        $workspaceUrl = "https://api.fabric.microsoft.com/v1/workspaces/$WorkspaceId"
        $workspace = Invoke-RestMethod -Uri $workspaceUrl -Method Get -Headers $headers
        
        Write-Host "`nWorkspace Details:" -ForegroundColor Cyan
        Write-Host "  ID: $($workspace.id)" -ForegroundColor Yellow
        Write-Host "  Name: $($workspace.displayName)" -ForegroundColor Yellow
        Write-Host "  Capacity ID: $($workspace.capacityId)" -ForegroundColor Yellow
        Write-Host "  State: $($workspace.state)" -ForegroundColor Yellow
        Write-Host "  Type: $($workspace.type)" -ForegroundColor Yellow
        Write-Host "  Created: $($workspace.createdDateTime)" -ForegroundColor Yellow
        Write-Host "  Modified: $($workspace.lastModifiedDateTime)" -ForegroundColor Yellow

        # Get items in workspace
        Write-Host "`nRetrieving workspace items..." -ForegroundColor Cyan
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

        Write-Host "`nItems Summary:" -ForegroundColor Cyan
        $itemsByType = $allItems | Group-Object -Property type
        foreach ($group in $itemsByType) {
            Write-Host "  $($group.Name): $($group.Count)" -ForegroundColor Yellow
        }
        Write-Host "  Total: $($allItems.Count)" -ForegroundColor Yellow
    }
    else {
        # List all workspaces
        Write-Host "`nRetrieving all workspaces..." -ForegroundColor Cyan
        $workspacesUrl = "https://api.fabric.microsoft.com/v1/workspaces"
        $allWorkspaces = @()
        $continuationToken = $null
        
        do {
            $requestUrl = $workspacesUrl
            if ($continuationToken) {
                $requestUrl += "?continuationToken=$continuationToken"
            }
            
            $response = Invoke-RestMethod -Uri $requestUrl -Method Get -Headers $headers
            $allWorkspaces += $response.value
            $continuationToken = $response.continuationToken
        } while ($continuationToken)

        Write-Host "`nFound $($allWorkspaces.Count) workspace(s):" -ForegroundColor Cyan
        Write-Host ""
        
        foreach ($workspace in $allWorkspaces) {
            Write-Host "Workspace: $($workspace.displayName)" -ForegroundColor Yellow
            Write-Host "  ID: $($workspace.id)" -ForegroundColor White
            Write-Host "  Capacity ID: $($workspace.capacityId)" -ForegroundColor White
            Write-Host "  State: $($workspace.state)" -ForegroundColor White
            Write-Host ""
        }

        # Export to CSV
        $csvPath = "workspaces-export-$(Get-Date -Format 'yyyyMMdd-HHmmss').csv"
        $allWorkspaces | Select-Object id, displayName, capacityId, state, type, createdDateTime, lastModifiedDateTime | 
            Export-Csv -Path $csvPath -NoTypeInformation
        Write-Host "Workspace list exported to: $csvPath" -ForegroundColor Green
    }

    Write-Host "`n=========================================="
    Write-Host "Completed successfully!" -ForegroundColor Green
    Write-Host "=========================================="
}
catch {
    Write-Host "`n=========================================="
    Write-Host "Failed!" -ForegroundColor Red
    Write-Host "Error: $_" -ForegroundColor Red
    Write-Host "=========================================="
    exit 1
}
