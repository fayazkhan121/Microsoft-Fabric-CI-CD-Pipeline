<#
.SYNOPSIS
    Authenticates to Azure and retrieves access token for Fabric API.

.DESCRIPTION
    Helper function for authenticating to Azure using Service Principal credentials
    and retrieving an access token for Microsoft Fabric API calls.

.PARAMETER TenantId
    Azure AD Tenant ID

.PARAMETER ClientId
    Service Principal Client ID

.PARAMETER ClientSecret
    Service Principal Client Secret

.OUTPUTS
    String - Access token for Fabric API

.EXAMPLE
    $token = Get-AzureAccessToken -TenantId "tenant-guid" -ClientId "client-guid" -ClientSecret "secret"
#>

function Get-AzureAccessToken {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$TenantId,
        
        [Parameter(Mandatory = $true)]
        [string]$ClientId,
        
        [Parameter(Mandatory = $true)]
        [string]$ClientSecret
    )

    try {
        # Login using Azure CLI
        $env:AZURE_CLIENT_ID = $ClientId
        $env:AZURE_CLIENT_SECRET = $ClientSecret
        $env:AZURE_TENANT_ID = $TenantId

        # Get access token for Fabric API
        # Fabric uses Power BI API endpoint
        $tokenResponse = az account get-access-token `
            --resource "https://analysis.windows.net/powerbi/api" `
            --tenant $TenantId `
            --query accessToken `
            -o tsv

        if ($tokenResponse) {
            return $tokenResponse
        }
        else {
            throw "Failed to retrieve access token"
        }
    }
    catch {
        # Fallback: Use REST API directly if Azure CLI is not available
        Write-Host "Attempting authentication via REST API..." -ForegroundColor Yellow
        
        $tokenUrl = "https://login.microsoftonline.com/$TenantId/oauth2/v2.0/token"
        $body = @{
            client_id = $ClientId
            client_secret = $ClientSecret
            scope = "https://analysis.windows.net/powerbi/api/.default"
            grant_type = "client_credentials"
        }

        $response = Invoke-RestMethod -Uri $tokenUrl -Method Post -Body $body -ContentType "application/x-www-form-urlencoded"
        
        if ($response.access_token) {
            return $response.access_token
        }
        else {
            throw "Failed to retrieve access token via REST API: $_"
        }
    }
}

# Export function
Export-ModuleMember -Function Get-AzureAccessToken
