<#
.SYNOPSIS
    Runs security scans on all Fabric workspaces and generates compliance report.

.DESCRIPTION
    This script automates security scanning across multiple workspaces:
    - Scans all configured workspaces
    - Generates comprehensive reports
    - Checks compliance status
    - Creates action items

.PARAMETER ConfigPath
    Path to configuration file with workspace details

.PARAMETER TenantId
    Azure AD Tenant ID

.PARAMETER ClientId
    Service Principal Client ID

.PARAMETER ClientSecret
    Service Principal Client Secret

.PARAMETER ScanLevel
    Security scan level (Basic, Standard, Comprehensive)

.PARAMETER ComplianceFramework
    Compliance framework to validate (SOC2, ISO27001, GDPR, HIPAA, All)

.PARAMETER OutputPath
    Path for scan reports

.EXAMPLE
    .\Run-SecurityScans.ps1 -ConfigPath ".\config\workspaces.json" -TenantId "tenant-guid" -ClientId "client-guid" -ClientSecret "secret"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$ConfigPath = ".\config\workspaces.json",
    
    [Parameter(Mandatory = $true)]
    [string]$TenantId,
    
    [Parameter(Mandatory = $true)]
    [string]$ClientId,
    
    [Parameter(Mandatory = $true)]
    [string]$ClientSecret,
    
    [Parameter(Mandatory = $false)]
    [ValidateSet("Basic", "Standard", "Comprehensive")]
    [string]$ScanLevel = "Comprehensive",
    
    [Parameter(Mandatory = $false)]
    [ValidateSet("SOC2", "ISO27001", "GDPR", "HIPAA", "All")]
    [string]$ComplianceFramework = "All",
    
    [Parameter(Mandatory = $false)]
    [string]$OutputPath = ".\security-reports"
)

$ErrorActionPreference = "Stop"

# Import helper functions
$scriptPath = Split-Path -Parent $MyInvocation.MyCommand.Path
. "$scriptPath\Security-ScanFabric.ps1"

Write-Host "=========================================="
Write-Host "Automated Security Scanning"
Write-Host "Scan Level: $ScanLevel"
Write-Host "Compliance: $ComplianceFramework"
Write-Host "=========================================="

try {
    # Create output directory
    $timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $reportDir = Join-Path $OutputPath "scan-report-$timestamp"
    New-Item -ItemType Directory -Path $reportDir -Force | Out-Null

    # Load workspace configuration
    Write-Host "`n[1/4] Loading workspace configuration..." -ForegroundColor Cyan
    $workspaces = @()
    
    if (Test-Path $ConfigPath) {
        $config = Get-Content $ConfigPath -Raw | ConvertFrom-Json
        $workspaces = $config.workspaces
        Write-Host "✓ Loaded $($workspaces.Count) workspace(s) from config" -ForegroundColor Green
    }
    else {
        # Fallback: Use environment configs
        Write-Host "Config file not found, using environment configs..." -ForegroundColor Yellow
        $envConfigs = Get-ChildItem -Path ".\config\environments" -Filter "*.json"
        foreach ($envConfig in $envConfigs) {
            $env = Get-Content $envConfig.FullName -Raw | ConvertFrom-Json
            $workspaces += @{
                id = $env.workspaceId
                name = $envConfig.BaseName
                environment = $envConfig.BaseName
            }
        }
        Write-Host "✓ Found $($workspaces.Count) workspace(s) from environment configs" -ForegroundColor Green
    }

    if ($workspaces.Count -eq 0) {
        throw "No workspaces found to scan"
    }

    # Run scans
    Write-Host "`n[2/4] Running security scans..." -ForegroundColor Cyan
    $scanResults = @()
    $overallSummary = @{
        total = 0
        critical = 0
        high = 0
        medium = 0
        low = 0
        passed = 0
    }

    foreach ($workspace in $workspaces) {
        Write-Host "`nScanning workspace: $($workspace.name) ($($workspace.id))" -ForegroundColor Yellow
        
        try {
            # Run security scan
            $scanOutput = & "$scriptPath\Security-ScanFabric.ps1" `
                -WorkspaceId $workspace.id `
                -TenantId $TenantId `
                -ClientId $ClientId `
                -ClientSecret $ClientSecret `
                -ScanLevel $ScanLevel `
                -ComplianceFramework $ComplianceFramework `
                -ErrorAction Stop
            
            # Load scan results
            $scanFiles = Get-ChildItem -Path ".\security-scans" -Filter "scan-*.json" | Sort-Object LastWriteTime -Descending | Select-Object -First 1
            if ($scanFiles) {
                $scanResult = Get-Content $scanFiles.FullName -Raw | ConvertFrom-Json
                $scanResult | Add-Member -NotePropertyName "workspaceName" -NotePropertyValue $workspace.name
                $scanResult | Add-Member -NotePropertyName "environment" -NotePropertyValue $workspace.environment
                $scanResults += $scanResult
                
                # Aggregate summary
                $overallSummary.total += $scanResult.summary.total
                $overallSummary.critical += $scanResult.summary.critical
                $overallSummary.high += $scanResult.summary.high
                $overallSummary.medium += $scanResult.summary.medium
                $overallSummary.low += $scanResult.summary.low
                $overallSummary.passed += $scanResult.summary.passed
            }
        }
        catch {
            Write-Warning "Failed to scan workspace $($workspace.name): $_"
            $scanResults += @{
                workspaceId = $workspace.id
                workspaceName = $workspace.name
                status = "Failed"
                error = $_.Exception.Message
            }
        }
    }

    # Generate comprehensive report
    Write-Host "`n[3/4] Generating comprehensive report..." -ForegroundColor Cyan
    $report = @{
        reportDate = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        scanLevel = $ScanLevel
        complianceFramework = $ComplianceFramework
        summary = $overallSummary
        workspaces = $scanResults
        recommendations = @()
    }

    # Generate recommendations
    if ($overallSummary.critical -gt 0) {
        $report.recommendations += "URGENT: Address $($overallSummary.critical) critical finding(s) immediately"
    }
    if ($overallSummary.high -gt 0) {
        $report.recommendations += "HIGH PRIORITY: Address $($overallSummary.high) high severity finding(s)"
    }
    if ($overallSummary.medium -gt 0) {
        $report.recommendations += "Review $($overallSummary.medium) medium severity finding(s)"
    }

    # Save report
    $reportPath = Join-Path $reportDir "security-report.json"
    $report | ConvertTo-Json -Depth 10 | Set-Content -Path $reportPath -Encoding UTF8

    # Generate CSV summary
    $csvData = @()
    foreach ($workspaceResult in $scanResults) {
        if ($workspaceResult.summary) {
            $csvData += [PSCustomObject]@{
                WorkspaceName = $workspaceResult.workspaceName
                WorkspaceId = $workspaceResult.workspaceId
                Environment = $workspaceResult.environment
                TotalFindings = $workspaceResult.summary.total
                Critical = $workspaceResult.summary.critical
                High = $workspaceResult.summary.high
                Medium = $workspaceResult.summary.medium
                Low = $workspaceResult.summary.low
                Passed = $workspaceResult.summary.passed
                Status = if ($workspaceResult.summary.critical -gt 0 -or $workspaceResult.summary.high -gt 0) { "FAIL" } else { "PASS" }
            }
        }
    }
    $csvPath = Join-Path $reportDir "security-summary.csv"
    $csvData | Export-Csv -Path $csvPath -NoTypeInformation

    # Display summary
    Write-Host "`n[4/4] Scan Summary" -ForegroundColor Cyan
    Write-Host "=========================================="
    Write-Host "Workspaces Scanned: $($workspaces.Count)" -ForegroundColor White
    Write-Host "Total Findings: $($overallSummary.total)" -ForegroundColor White
    Write-Host "  Critical: $($overallSummary.critical)" -ForegroundColor $(if ($overallSummary.critical -gt 0) { "Red" } else { "Green" })
    Write-Host "  High: $($overallSummary.high)" -ForegroundColor $(if ($overallSummary.high -gt 0) { "Red" } else { "Green" })
    Write-Host "  Medium: $($overallSummary.medium)" -ForegroundColor $(if ($overallSummary.medium -gt 0) { "Yellow" } else { "White" })
    Write-Host "  Low: $($overallSummary.low)" -ForegroundColor $(if ($overallSummary.low -gt 0) { "Yellow" } else { "White" })
    Write-Host "  Passed: $($overallSummary.passed)" -ForegroundColor Green
    Write-Host "=========================================="
    Write-Host "`nReports saved to: $reportDir" -ForegroundColor Cyan
    Write-Host "  - security-report.json (detailed)" -ForegroundColor Gray
    Write-Host "  - security-summary.csv (summary)" -ForegroundColor Gray

    # Exit with error if critical or high findings
    if ($overallSummary.critical -gt 0 -or $overallSummary.high -gt 0) {
        Write-Host "`n⚠ Security scan found critical or high severity issues!" -ForegroundColor Red
        exit 1
    }
}
catch {
    Write-Host "`n=========================================="
    Write-Host "Security scanning failed!" -ForegroundColor Red
    Write-Host "Error: $_" -ForegroundColor Red
    Write-Host "=========================================="
    exit 1
}
