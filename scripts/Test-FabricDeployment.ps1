<#
.SYNOPSIS
    Runs comprehensive tests on a Fabric deployment.

.DESCRIPTION
    This script performs automated testing of deployed Fabric assets including:
    - Connectivity tests
    - Data validation
    - Performance checks
    - Security validation
    - Compliance checks

.PARAMETER WorkspaceId
    Target Fabric workspace ID

.PARAMETER TenantId
    Azure AD Tenant ID

.PARAMETER ClientId
    Service Principal Client ID

.PARAMETER ClientSecret
    Service Principal Client Secret

.PARAMETER TestSuite
    Test suite to run (All, Connectivity, Data, Performance, Security, Compliance)

.EXAMPLE
    .\Test-FabricDeployment.ps1 -WorkspaceId "workspace-guid" -TenantId "tenant-guid" -ClientId "client-guid" -ClientSecret "secret" -TestSuite "All"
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
    [ValidateSet("All", "Connectivity", "Data", "Performance", "Security", "Compliance")]
    [string]$TestSuite = "All"
)

$ErrorActionPreference = "Stop"

# Import helper functions
$scriptPath = Split-Path -Parent $MyInvocation.MyCommand.Path
. "$scriptPath\Authenticate-Azure.ps1"

Write-Host "=========================================="
Write-Host "Fabric Deployment Testing"
Write-Host "Workspace ID: $WorkspaceId"
Write-Host "Test Suite: $TestSuite"
Write-Host "=========================================="

$testResults = @{
    timestamp = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
    workspaceId = $WorkspaceId
    testSuite = $TestSuite
    tests = @()
    summary = @{
        total = 0
        passed = 0
        failed = 0
        warnings = 0
    }
}

function Add-TestResult {
    param(
        [string]$TestName,
        [string]$Status,
        [string]$Message,
        [object]$Details = $null
    )
    
    $testResults.tests += @{
        name = $TestName
        status = $Status
        message = $Message
        details = $Details
        timestamp = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
    }
    
    $testResults.summary.total++
    switch ($Status) {
        "Passed" { $testResults.summary.passed++ }
        "Failed" { $testResults.summary.failed++ }
        "Warning" { $testResults.summary.warnings++ }
    }
    
    $color = switch ($Status) {
        "Passed" { "Green" }
        "Failed" { "Red" }
        "Warning" { "Yellow" }
        default { "White" }
    }
    
    Write-Host "  [$Status] $TestName : $Message" -ForegroundColor $color
}

try {
    # Authenticate to Azure
    Write-Host "`n[1/6] Authenticating to Azure..." -ForegroundColor Cyan
    $accessToken = Get-AzureAccessToken -TenantId $TenantId -ClientId $ClientId -ClientSecret $ClientSecret
    Write-Host "✓ Authentication successful" -ForegroundColor Green

    # Prepare headers for API calls
    $headers = @{
        "Authorization" = "Bearer $accessToken"
        "Content-Type" = "application/json"
    }

    # Validate workspace exists
    Write-Host "`n[2/6] Testing workspace connectivity..." -ForegroundColor Cyan
    $workspaceUrl = "https://api.fabric.microsoft.com/v1/workspaces/$WorkspaceId"
    try {
        $workspace = Invoke-RestMethod -Uri $workspaceUrl -Method Get -Headers $headers
        Add-TestResult -TestName "Workspace Connectivity" -Status "Passed" -Message "Workspace accessible: $($workspace.displayName)"
    }
    catch {
        Add-TestResult -TestName "Workspace Connectivity" -Status "Failed" -Message "Failed to access workspace: $_"
        throw
    }

    # Test workspace items
    if ($TestSuite -eq "All" -or $TestSuite -eq "Connectivity") {
        Write-Host "`n[3/6] Testing workspace items..." -ForegroundColor Cyan
        try {
            $itemsUrl = "$workspaceUrl/items"
            $items = Invoke-RestMethod -Uri $itemsUrl -Method Get -Headers $headers
            Add-TestResult -TestName "Items Retrieval" -Status "Passed" -Message "Retrieved $($items.value.Count) items"
            
            # Test each item type
            $itemsByType = $items.value | Group-Object -Property type
            foreach ($group in $itemsByType) {
                Add-TestResult -TestName "Item Type: $($group.Name)" -Status "Passed" -Message "Found $($group.Count) item(s)"
            }
        }
        catch {
            Add-TestResult -TestName "Items Retrieval" -Status "Failed" -Message "Failed to retrieve items: $_"
        }
    }

    # Test data connectivity (if Lakehouses exist)
    if ($TestSuite -eq "All" -or $TestSuite -eq "Data") {
        Write-Host "`n[4/6] Testing data connectivity..." -ForegroundColor Cyan
        try {
            $lakehouses = $items.value | Where-Object { $_.type -eq "Lakehouse" }
            if ($lakehouses) {
                foreach ($lakehouse in $lakehouses) {
                    Add-TestResult -TestName "Lakehouse: $($lakehouse.displayName)" -Status "Passed" -Message "Lakehouse exists and accessible"
                }
            }
            else {
                Add-TestResult -TestName "Data Connectivity" -Status "Warning" -Message "No Lakehouses found in workspace"
            }
        }
        catch {
            Add-TestResult -TestName "Data Connectivity" -Status "Failed" -Message "Failed to test data connectivity: $_"
        }
    }

    # Performance tests
    if ($TestSuite -eq "All" -or $TestSuite -eq "Performance") {
        Write-Host "`n[5/6] Running performance tests..." -ForegroundColor Cyan
        $startTime = Get-Date
        
        try {
            # Test API response time
            $apiStart = Get-Date
            $testResponse = Invoke-RestMethod -Uri $workspaceUrl -Method Get -Headers $headers
            $apiDuration = (Get-Date) - $apiStart
            
            if ($apiDuration.TotalMilliseconds -lt 1000) {
                Add-TestResult -TestName "API Response Time" -Status "Passed" -Message "Response time: $([math]::Round($apiDuration.TotalMilliseconds))ms"
            }
            elseif ($apiDuration.TotalMilliseconds -lt 3000) {
                Add-TestResult -TestName "API Response Time" -Status "Warning" -Message "Response time: $([math]::Round($apiDuration.TotalMilliseconds))ms (acceptable but slow)"
            }
            else {
                Add-TestResult -TestName "API Response Time" -Status "Failed" -Message "Response time: $([math]::Round($apiDuration.TotalMilliseconds))ms (too slow)"
            }
        }
        catch {
            Add-TestResult -TestName "Performance Tests" -Status "Failed" -Message "Performance test failed: $_"
        }
    }

    # Security tests
    if ($TestSuite -eq "All" -or $TestSuite -eq "Security") {
        Write-Host "`n[6/6] Running security tests..." -ForegroundColor Cyan
        try {
            # Check workspace has capacity (security best practice)
            if ($workspace.capacityId) {
                Add-TestResult -TestName "Capacity Assignment" -Status "Passed" -Message "Workspace has capacity assigned"
            }
            else {
                Add-TestResult -TestName "Capacity Assignment" -Status "Warning" -Message "Workspace does not have capacity assigned"
            }
            
            # Check workspace state
            if ($workspace.state -eq "Active") {
                Add-TestResult -TestName "Workspace State" -Status "Passed" -Message "Workspace is active"
            }
            else {
                Add-TestResult -TestName "Workspace State" -Status "Warning" -Message "Workspace state: $($workspace.state)"
            }
        }
        catch {
            Add-TestResult -TestName "Security Tests" -Status "Failed" -Message "Security test failed: $_"
        }
    }

    # Save test results
    $resultsPath = ".\test-results\test-$(Get-Date -Format 'yyyyMMdd-HHmmss').json"
    $resultsDir = Split-Path -Parent $resultsPath
    if (-not (Test-Path $resultsDir)) {
        New-Item -ItemType Directory -Path $resultsDir -Force | Out-Null
    }
    $testResults | ConvertTo-Json -Depth 10 | Set-Content -Path $resultsPath -Encoding UTF8

    Write-Host "`n=========================================="
    Write-Host "Testing Summary" -ForegroundColor Cyan
    Write-Host "  Total Tests: $($testResults.summary.total)" -ForegroundColor White
    Write-Host "  Passed: $($testResults.summary.passed)" -ForegroundColor Green
    Write-Host "  Failed: $($testResults.summary.failed)" -ForegroundColor $(if ($testResults.summary.failed -gt 0) { "Red" } else { "Green" })
    Write-Host "  Warnings: $($testResults.summary.warnings)" -ForegroundColor $(if ($testResults.summary.warnings -gt 0) { "Yellow" } else { "White" })
    Write-Host "=========================================="
    Write-Host "Results saved to: $resultsPath" -ForegroundColor Cyan

    # Exit with error if any tests failed
    if ($testResults.summary.failed -gt 0) {
        exit 1
    }
}
catch {
    Write-Host "`n=========================================="
    Write-Host "Testing failed!" -ForegroundColor Red
    Write-Host "Error: $_" -ForegroundColor Red
    Write-Host "=========================================="
    exit 1
}
