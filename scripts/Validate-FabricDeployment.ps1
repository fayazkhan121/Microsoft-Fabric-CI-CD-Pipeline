<#
.SYNOPSIS
    Validates a Fabric deployment by checking workspace items.

.DESCRIPTION
    This script validates that all expected items exist in the target workspace
    and verifies their configuration.

.PARAMETER WorkspaceId
    Target Fabric workspace ID

.PARAMETER TenantId
    Azure AD Tenant ID

.PARAMETER ClientId
    Service Principal Client ID

.PARAMETER ClientSecret
    Service Principal Client Secret

.PARAMETER ExpectedItems
    Path to JSON file containing expected items (optional)

.EXAMPLE
    .\Validate-FabricDeployment.ps1 -WorkspaceId "workspace-guid" -TenantId "tenant-guid" -ClientId "client-guid" -ClientSecret "secret"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$WorkspaceId,
    
    [Parameter(Mandatory = $true)]
    [string]$TenantId,
    
    [Parameter(Mandatory = $true)]
    [string]$ClientId,
    
    [Parameter(Mandatory = $true)]
    [string]$ClientSecret,
    
    [Parameter(Mandatory = $false)]
    [string]$ExpectedItems
)

$ErrorActionPreference = "Stop"

# Import helper functions
$scriptPath = Split-Path -Parent $MyInvocation.MyCommand.Path
. "$scriptPath\Authenticate-Azure.ps1"

Write-Host "=========================================="
Write-Host "Fabric Deployment Validation"
Write-Host "Workspace ID: $WorkspaceId"
Write-Host "=========================================="

try {
    # Authenticate to Azure
    Write-Host "`n[1/3] Authenticating to Azure..." -ForegroundColor Cyan
    $accessToken = Get-AzureAccessToken -TenantId $TenantId -ClientId $ClientId -ClientSecret $ClientSecret
    Write-Host "✓ Authentication successful" -ForegroundColor Green

    # Prepare headers for API calls
    $headers = @{
        "Authorization" = "Bearer $accessToken"
        "Content-Type" = "application/json"
    }

    # Validate workspace exists
    Write-Host "`n[2/3] Validating workspace..." -ForegroundColor Cyan
    $workspaceUrl = "https://api.fabric.microsoft.com/v1/workspaces/$WorkspaceId"
    try {
        $workspace = Invoke-RestMethod -Uri $workspaceUrl -Method Get -Headers $headers
        Write-Host "✓ Workspace validated: $($workspace.displayName)" -ForegroundColor Green
        Write-Host "  Capacity ID: $($workspace.capacityId)" -ForegroundColor Gray
        Write-Host "  State: $($workspace.state)" -ForegroundColor Gray
    }
    catch {
        throw "Failed to access workspace: $_"
    }

    # Get all items from workspace
    Write-Host "`n[3/3] Validating workspace items..." -ForegroundColor Cyan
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
    
    Write-Host "✓ Found $($allItems.Count) items in workspace" -ForegroundColor Green

    # Group items by type
    $itemsByType = $allItems | Group-Object -Property type
    Write-Host "`nItem Summary:" -ForegroundColor Cyan
    foreach ($group in $itemsByType) {
        Write-Host "  $($group.Name): $($group.Count)" -ForegroundColor Yellow
    }

    # Validate expected items if provided
    if ($ExpectedItems -and (Test-Path $ExpectedItems)) {
        Write-Host "`nValidating against expected items..." -ForegroundColor Cyan
        $expected = Get-Content $ExpectedItems -Raw | ConvertFrom-Json
        
        $validationResults = @()
        foreach ($expectedItem in $expected.items) {
            $found = $allItems | Where-Object { 
                $_.displayName -eq $expectedItem.name -and 
                $_.type -eq $expectedItem.type 
            }
            
            if ($found) {
                Write-Host "  ✓ $($expectedItem.name) ($($expectedItem.type))" -ForegroundColor Green
                $validationResults += @{
                    name = $expectedItem.name
                    type = $expectedItem.type
                    status = "Found"
                }
            }
            else {
                Write-Host "  ✗ $($expectedItem.name) ($($expectedItem.type)) - NOT FOUND" -ForegroundColor Red
                $validationResults += @{
                    name = $expectedItem.name
                    type = $expectedItem.type
                    status = "Missing"
                }
            }
        }
        
        $missingCount = ($validationResults | Where-Object { $_.status -eq "Missing" }).Count
        if ($missingCount -gt 0) {
            Write-Host "`n⚠ Validation failed: $missingCount item(s) missing" -ForegroundColor Red
            exit 1
        }
        else {
            Write-Host "`n✓ All expected items found" -ForegroundColor Green
        }
    }

    # Validate workspace capacity
    if (-not $workspace.capacityId) {
        Write-Warning "Workspace does not have a capacity assigned"
    }

    Write-Host "`n=========================================="
    Write-Host "Validation completed successfully!" -ForegroundColor Green
    Write-Host "=========================================="
}
catch {
    Write-Host "`n=========================================="
    Write-Host "Validation failed!" -ForegroundColor Red
    Write-Host "Error: $_" -ForegroundColor Red
    Write-Host "=========================================="
    exit 1
}
