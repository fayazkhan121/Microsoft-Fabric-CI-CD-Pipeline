# Fabric API Reference Guide

This document provides examples and best practices for using the Microsoft Fabric REST API in automation scripts.

## Authentication

### Service Principal Authentication

```powershell
# Using Azure CLI
$token = az account get-access-token `
    --resource "https://analysis.windows.net/powerbi/api" `
    --query accessToken -o tsv

# Using REST API directly
$tokenUrl = "https://login.microsoftonline.com/$TenantId/oauth2/v2.0/token"
$body = @{
    client_id = $ClientId
    client_secret = $ClientSecret
    scope = "https://analysis.windows.net/powerbi/api/.default"
    grant_type = "client_credentials"
}
$response = Invoke-RestMethod -Uri $tokenUrl -Method Post -Body $body
$token = $response.access_token
```

## API Base URLs

- **Fabric API**: `https://api.fabric.microsoft.com/v1`
- **Power BI API**: `https://api.powerbi.com`

## Common Operations

### List Workspaces

```powershell
$headers = @{
    "Authorization" = "Bearer $token"
}
$workspaces = Invoke-RestMethod `
    -Uri "https://api.fabric.microsoft.com/v1/workspaces" `
    -Method Get `
    -Headers $headers
```

### Get Workspace Details

```powershell
$workspace = Invoke-RestMethod `
    -Uri "https://api.fabric.microsoft.com/v1/workspaces/$WorkspaceId" `
    -Method Get `
    -Headers $headers
```

### List Workspace Items

```powershell
$items = Invoke-RestMethod `
    -Uri "https://api.fabric.microsoft.com/v1/workspaces/$WorkspaceId/items" `
    -Method Get `
    -Headers $headers
```

### Create Lakehouse

```powershell
$body = @{
    displayName = "My Lakehouse"
    type = "Lakehouse"
} | ConvertTo-Json

$lakehouse = Invoke-RestMethod `
    -Uri "https://api.fabric.microsoft.com/v1/workspaces/$WorkspaceId/items" `
    -Method Post `
    -Headers $headers `
    -Body $body
```

### Create Data Pipeline

```powershell
$body = @{
    displayName = "My Pipeline"
    type = "Pipeline"
    definition = @{
        # Pipeline definition JSON
    }
} | ConvertTo-Json -Depth 10

$pipeline = Invoke-RestMethod `
    -Uri "https://api.fabric.microsoft.com/v1/workspaces/$WorkspaceId/items" `
    -Method Post `
    -Headers $headers `
    -Body $body
```

### Create Notebook

```powershell
$notebookContent = Get-Content "notebook.ipynb" -Raw

$body = @{
    displayName = "My Notebook"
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

$notebook = Invoke-RestMethod `
    -Uri "https://api.fabric.microsoft.com/v1/workspaces/$WorkspaceId/items" `
    -Method Post `
    -Headers $headers `
    -Body $body
```

## Pagination

Fabric API uses continuation tokens for pagination:

```powershell
$allItems = @()
$continuationToken = $null

do {
    $url = "https://api.fabric.microsoft.com/v1/workspaces/$WorkspaceId/items"
    if ($continuationToken) {
        $url += "?continuationToken=$continuationToken"
    }
    
    $response = Invoke-RestMethod -Uri $url -Method Get -Headers $headers
    $allItems += $response.value
    $continuationToken = $response.continuationToken
} while ($continuationToken)
```

## Error Handling

### Retry Logic

```powershell
function Invoke-FabricApiWithRetry {
    param(
        [string]$Uri,
        [hashtable]$Headers,
        [string]$Method = "Get",
        [object]$Body = $null,
        [int]$MaxRetries = 3,
        [int]$RetryDelaySeconds = 5
    )
    
    $attempt = 0
    while ($attempt -lt $MaxRetries) {
        try {
            if ($Body) {
                return Invoke-RestMethod -Uri $Uri -Method $Method -Headers $Headers -Body $Body
            }
            else {
                return Invoke-RestMethod -Uri $Uri -Method $Method -Headers $Headers
            }
        }
        catch {
            $attempt++
            if ($attempt -ge $MaxRetries) {
                throw
            }
            
            $statusCode = $_.Exception.Response.StatusCode.value__
            if ($statusCode -eq 429 -or $statusCode -ge 500) {
                Write-Warning "Request failed (attempt $attempt/$MaxRetries). Retrying in $RetryDelaySeconds seconds..."
                Start-Sleep -Seconds $RetryDelaySeconds
            }
            else {
                throw
            }
        }
    }
}
```

### Rate Limiting

Fabric API has rate limits. Implement exponential backoff:

```powershell
$delay = 1
$maxDelay = 60

try {
    # API call
}
catch {
    if ($_.Exception.Response.StatusCode -eq 429) {
        Write-Warning "Rate limited. Waiting $delay seconds..."
        Start-Sleep -Seconds $delay
        $delay = [Math]::Min($delay * 2, $maxDelay)
        # Retry
    }
}
```

## Best Practices

### 1. Token Caching

Cache access tokens to avoid unnecessary authentication:

```powershell
$script:tokenCache = @{}

function Get-CachedToken {
    param([string]$TenantId, [string]$ClientId, [string]$ClientSecret)
    
    $cacheKey = "$TenantId-$ClientId"
    if ($script:tokenCache[$cacheKey] -and $script:tokenCache[$cacheKey].Expires -gt (Get-Date)) {
        return $script:tokenCache[$cacheKey].Token
    }
    
    $token = Get-AzureAccessToken -TenantId $TenantId -ClientId $ClientId -ClientSecret $ClientSecret
    $script:tokenCache[$cacheKey] = @{
        Token = $token
        Expires = (Get-Date).AddMinutes(55) # Tokens typically valid for 1 hour
    }
    
    return $token
}
```

### 2. Batch Operations

When possible, batch operations to reduce API calls:

```powershell
# Instead of creating items one by one
foreach ($item in $items) {
    # Create item
}

# Consider batching if API supports it
# (Note: Fabric API may not support batching, but structure code for it)
```

### 3. Idempotency

Make operations idempotent:

```powershell
# Check if item exists before creating
$existing = Get-ItemIfExists -WorkspaceId $WorkspaceId -ItemName $ItemName
if (-not $existing) {
    Create-Item -WorkspaceId $WorkspaceId -ItemName $ItemName
}
```

### 4. Logging

Log all API operations:

```powershell
function Invoke-FabricApi {
    param([string]$Uri, [string]$Method, [hashtable]$Headers)
    
    Write-Host "[API] $Method $Uri" -ForegroundColor Cyan
    $startTime = Get-Date
    
    try {
        $result = Invoke-RestMethod -Uri $Uri -Method $Method -Headers $Headers
        $duration = (Get-Date) - $startTime
        Write-Host "[API] Success ($($duration.TotalSeconds)s)" -ForegroundColor Green
        return $result
    }
    catch {
        $duration = (Get-Date) - $startTime
        Write-Host "[API] Failed ($($duration.TotalSeconds)s): $_" -ForegroundColor Red
        throw
    }
}
```

## Common Item Types

| Type | Description | API Endpoint |
|------|-------------|--------------|
| Lakehouse | Data lake storage | `/workspaces/{id}/items` |
| Warehouse | SQL analytics | `/workspaces/{id}/items` |
| Pipeline | Data pipeline | `/workspaces/{id}/items` |
| Notebook | Jupyter notebook | `/workspaces/{id}/items` |
| SemanticModel | Power BI semantic model | `/workspaces/{id}/items` |
| Report | Power BI report | `/workspaces/{id}/items` |
| Dataflow | Dataflow | `/workspaces/{id}/items` |

## API Limits

- **Rate Limit**: Varies by endpoint and subscription tier
- **Request Size**: Typically 10MB max
- **Timeout**: 300 seconds recommended
- **Pagination**: 1000 items per page (may vary)

## Troubleshooting

### Common Errors

1. **401 Unauthorized**
   - Token expired or invalid
   - Service Principal lacks permissions

2. **403 Forbidden**
   - Insufficient permissions
   - Workspace access denied

3. **404 Not Found**
   - Workspace or item doesn't exist
   - Incorrect ID

4. **429 Too Many Requests**
   - Rate limit exceeded
   - Implement retry with backoff

### Debugging

Enable verbose logging:

```powershell
$VerbosePreference = "Continue"
$DebugPreference = "Continue"

# API calls will show detailed information
```

## Additional Resources

- [Fabric REST API Documentation](https://learn.microsoft.com/rest/api/fabric/)
- [Power BI REST API Documentation](https://learn.microsoft.com/rest/api/power-bi/)
- [Azure AD Authentication](https://learn.microsoft.com/azure/active-directory/develop/)
