<#
.SYNOPSIS
    Reviews compliance status across all workspaces and generates compliance report.

.DESCRIPTION
    This script provides comprehensive compliance review:
    - Runs compliance scans for all frameworks
    - Generates compliance reports
    - Identifies gaps
    - Creates remediation plans

.PARAMETER WorkspaceConfigPath
    Path to workspace configuration file

.PARAMETER TenantId
    Azure AD Tenant ID

.PARAMETER ClientId
    Service Principal Client ID

.PARAMETER ClientSecret
    Service Principal Client Secret

.PARAMETER ComplianceFrameworks
    Array of compliance frameworks to review

.PARAMETER OutputPath
    Path for compliance reports

.EXAMPLE
    .\Review-Compliance.ps1 -TenantId "tenant-guid" -ClientId "client-guid" -ClientSecret "secret" -ComplianceFrameworks @("SOC2", "ISO27001")
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$WorkspaceConfigPath = ".\config\workspaces.json",
    
    [Parameter(Mandatory = $true)]
    [string]$TenantId,
    
    [Parameter(Mandatory = $true)]
    [string]$ClientId,
    
    [Parameter(Mandatory = $true)]
    [string]$ClientSecret,
    
    [Parameter(Mandatory = $false)]
    [ValidateSet("SOC2", "ISO27001", "GDPR", "HIPAA", "All")]
    [string[]]$ComplianceFrameworks = @("All"),
    
    [Parameter(Mandatory = $false)]
    [string]$OutputPath = ".\compliance-reports"
)

$ErrorActionPreference = "Stop"

# Import helper functions
$scriptPath = Split-Path -Parent $MyInvocation.MyCommand.Path
. "$scriptPath\Security-ScanFabric.ps1"

Write-Host "=========================================="
Write-Host "Compliance Review"
Write-Host "Frameworks: $($ComplianceFrameworks -join ', ')"
Write-Host "=========================================="

try {
    # Create output directory
    $timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $reportDir = Join-Path $OutputPath "compliance-report-$timestamp"
    New-Item -ItemType Directory -Path $reportDir -Force | Out-Null

    # Load workspace configuration
    Write-Host "`n[1/4] Loading workspace configuration..." -ForegroundColor Cyan
    $workspaces = @()
    
    if (Test-Path $WorkspaceConfigPath) {
        $config = Get-Content $WorkspaceConfigPath -Raw | ConvertFrom-Json
        $workspaces = $config.workspaces
    }
    else {
        $envConfigs = Get-ChildItem -Path ".\config\environments" -Filter "*.json"
        foreach ($envConfig in $envConfigs) {
            $env = Get-Content $envConfig.FullName -Raw | ConvertFrom-Json
            $workspaces += @{
                id = $env.workspaceId
                name = $envConfig.BaseName
                environment = $envConfig.BaseName
            }
        }
    }
    
    Write-Host "✓ Found $($workspaces.Count) workspace(s)" -ForegroundColor Green

    # Determine frameworks to check
    if ($ComplianceFrameworks -contains "All") {
        $frameworks = @("SOC2", "ISO27001", "GDPR", "HIPAA")
    }
    else {
        $frameworks = $ComplianceFrameworks
    }

    # Run compliance scans
    Write-Host "`n[2/4] Running compliance scans..." -ForegroundColor Cyan
    $complianceResults = @{}
    
    foreach ($framework in $frameworks) {
        Write-Host "`nReviewing $framework compliance..." -ForegroundColor Yellow
        $frameworkResults = @{
            framework = $framework
            workspaces = @()
            overallStatus = "Compliant"
            findings = @()
        }

        foreach ($workspace in $workspaces) {
            Write-Host "  Scanning: $($workspace.name)" -ForegroundColor Gray
            
            try {
                # Run security scan with specific framework
                $null = & "$scriptPath\Security-ScanFabric.ps1" `
                    -WorkspaceId $workspace.id `
                    -TenantId $TenantId `
                    -ClientId $ClientId `
                    -ClientSecret $ClientSecret `
                    -ScanLevel "Comprehensive" `
                    -ComplianceFramework $framework `
                    -ErrorAction Stop
                
                # Load scan results
                $scanFiles = Get-ChildItem -Path ".\security-scans" -Filter "scan-*.json" | Sort-Object LastWriteTime -Descending | Select-Object -First 1
                if ($scanFiles) {
                    $scanResult = Get-Content $scanFiles.FullName -Raw | ConvertFrom-Json
                    
                    # Filter compliance-specific findings
                    $complianceFindings = $scanResult.findings | Where-Object { $_.category -like "*$framework*" }
                    $criticalFindings = $complianceFindings | Where-Object { $_.severity -in @("Critical", "High") }
                    
                    $workspaceResult = @{
                        workspaceId = $workspace.id
                        workspaceName = $workspace.name
                        environment = $workspace.environment
                        status = if ($criticalFindings.Count -eq 0) { "Compliant" } else { "Non-Compliant" }
                        findings = $complianceFindings
                        criticalCount = ($criticalFindings | Where-Object { $_.severity -eq "Critical" }).Count
                        highCount = ($criticalFindings | Where-Object { $_.severity -eq "High" }).Count
                    }
                    
                    $frameworkResults.workspaces += $workspaceResult
                    
                    if ($criticalFindings.Count -gt 0) {
                        $frameworkResults.overallStatus = "Non-Compliant"
                        $frameworkResults.findings += $criticalFindings
                    }
                }
            }
            catch {
                Write-Warning "Failed to scan workspace $($workspace.name) for $framework : $_"
            }
        }
        
        $complianceResults[$framework] = $frameworkResults
    }

    # Generate compliance report
    Write-Host "`n[3/4] Generating compliance report..." -ForegroundColor Cyan
    $report = @{
        reportDate = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        frameworks = $frameworks
        workspaces = $workspaces.Count
        results = $complianceResults
        summary = @{}
        recommendations = @()
    }

    # Calculate summary
    foreach ($framework in $frameworks) {
        $result = $complianceResults[$framework]
        $compliantCount = ($result.workspaces | Where-Object { $_.status -eq "Compliant" }).Count
        $nonCompliantCount = ($result.workspaces | Where-Object { $_.status -eq "Non-Compliant" }).Count
        
        $report.summary[$framework] = @{
            status = $result.overallStatus
            compliantWorkspaces = $compliantCount
            nonCompliantWorkspaces = $nonCompliantCount
            totalFindings = $result.findings.Count
        }
        
        if ($nonCompliantCount -gt 0) {
            $report.recommendations += "$framework : Address $nonCompliantCount non-compliant workspace(s)"
        }
    }

    # Save report
    $reportPath = Join-Path $reportDir "compliance-report.json"
    $report | ConvertTo-Json -Depth 10 | Set-Content -Path $reportPath -Encoding UTF8

    # Generate compliance matrix
    Write-Host "`n[4/4] Generating compliance matrix..." -ForegroundColor Cyan
    $matrixData = @()
    foreach ($workspace in $workspaces) {
        $row = [PSCustomObject]@{
            Workspace = $workspace.name
            Environment = $workspace.environment
        }
        
        foreach ($framework in $frameworks) {
            $workspaceResult = $complianceResults[$framework].workspaces | Where-Object { $_.workspaceId -eq $workspace.id }
            if ($workspaceResult) {
                $row | Add-Member -NotePropertyName $framework -NotePropertyValue $workspaceResult.status
            }
            else {
                $row | Add-Member -NotePropertyName $framework -NotePropertyValue "Not Scanned"
            }
        }
        
        $matrixData += $row
    }
    
    $matrixPath = Join-Path $reportDir "compliance-matrix.csv"
    $matrixData | Export-Csv -Path $matrixPath -NoTypeInformation

    # Display summary
    Write-Host "`n=========================================="
    Write-Host "Compliance Review Summary" -ForegroundColor Cyan
    Write-Host "=========================================="
    
    foreach ($framework in $frameworks) {
        $summary = $report.summary[$framework]
        $statusColor = if ($summary.status -eq "Compliant") { "Green" } else { "Red" }
        Write-Host "`n$framework :" -ForegroundColor Yellow
        Write-Host "  Status: $($summary.status)" -ForegroundColor $statusColor
        Write-Host "  Compliant: $($summary.compliantWorkspaces)" -ForegroundColor Green
        Write-Host "  Non-Compliant: $($summary.nonCompliantWorkspaces)" -ForegroundColor $(if ($summary.nonCompliantWorkspaces -gt 0) { "Red" } else { "Green" })
        Write-Host "  Findings: $($summary.totalFindings)" -ForegroundColor White
    }
    
    Write-Host "`n=========================================="
    Write-Host "`nReports saved to: $reportDir" -ForegroundColor Cyan
    Write-Host "  - compliance-report.json (detailed)" -ForegroundColor Gray
    Write-Host "  - compliance-matrix.csv (summary)" -ForegroundColor Gray
    
    if ($report.recommendations.Count -gt 0) {
        Write-Host "`nRecommendations:" -ForegroundColor Yellow
        foreach ($rec in $report.recommendations) {
            Write-Host "  - $rec" -ForegroundColor White
        }
    }
}
catch {
    Write-Host "`n=========================================="
    Write-Host "Compliance review failed!" -ForegroundColor Red
    Write-Host "Error: $_" -ForegroundColor Red
    Write-Host "=========================================="
    exit 1
}
