# Setup Guide - Microsoft Fabric CI/CD

This guide provides step-by-step instructions for setting up the CI/CD pipeline for Microsoft Fabric.

## Prerequisites

Before you begin, ensure you have:

1. **Azure Subscription** with Microsoft Fabric enabled
2. **Azure DevOps Organization** and Project
3. **Microsoft Fabric Workspaces** created for each environment (Dev, Test, Production)
4. **Azure CLI** installed (version 2.50.0 or later)
5. **PowerShell 7+** installed
6. **Fabric Administrator** permissions in your Azure AD tenant

## Step 1: Create Service Principal

Create an Azure Service Principal that will be used for authentication in the pipelines.

### Option A: Using Azure CLI

```powershell
# Login to Azure
az login

# Create Service Principal
az ad sp create-for-rbac `
  --name "Fabric-CICD-ServicePrincipal" `
  --role "Fabric Administrator" `
  --scopes "/subscriptions/<your-subscription-id>"

# Note the output values:
# - appId (Client ID)
# - password (Client Secret)
# - tenant (Tenant ID)
```

### Option B: Using Azure Portal

1. Go to Azure Portal → Azure Active Directory → App registrations
2. Click "New registration"
3. Name: `Fabric-CICD-ServicePrincipal`
4. Click "Register"
5. Note the **Application (client) ID** and **Directory (tenant) ID**
6. Go to "Certificates & secrets" → "New client secret"
7. Create a secret and note the value (you won't see it again)

### Grant Permissions

The Service Principal needs the following permissions:

1. **Fabric Administrator** role in Azure AD
2. **Contributor** role on the Fabric workspaces
3. **Power BI Service Administrator** (if managing Power BI assets)

```powershell
# Grant Fabric Administrator role
az role assignment create `
  --assignee <service-principal-client-id> `
  --role "Fabric Administrator" `
  --scope "/subscriptions/<subscription-id>"
```

## Step 2: Configure Azure DevOps

### 2.1 Create Service Connection

1. Go to Azure DevOps → Project Settings → Service connections
2. Click "New service connection" → "Azure Resource Manager"
3. Select "Service principal (automatic)"
4. Enter:
   - Subscription: Your Azure subscription
   - Resource group: (optional)
   - Service connection name: `AzureServiceConnection`
5. Click "Save"

### 2.2 Create Variable Groups

Create variable groups for each environment:

#### Common Configuration (`Fabric-Common-Config`)

1. Go to Pipelines → Library → Variable groups
2. Click "+ Variable group"
3. Name: `Fabric-Common-Config`
4. Add variables:
   - `AZURE_TENANT_ID`: Your Azure AD Tenant ID
   - `AZURE_CLIENT_ID`: Service Principal Client ID
   - `AZURE_CLIENT_SECRET`: Service Principal Secret (lock icon)
   - `AZURE_SUBSCRIPTION_ID`: Your Azure subscription ID
   - `AzureServiceConnection`: Name of your service connection

#### Dev Environment (`Fabric-Dev-Config`)

1. Create variable group: `Fabric-Dev-Config`
2. Add variables:
   - `FABRIC_WORKSPACE_ID_Dev`: Dev workspace ID
   - `FABRIC_CAPACITY_ID_Dev`: Dev capacity ID

#### Test Environment (`Fabric-Test-Config`)

1. Create variable group: `Fabric-Test-Config`
2. Add variables:
   - `FABRIC_WORKSPACE_ID_Test`: Test workspace ID
   - `FABRIC_CAPACITY_ID_Test`: Test capacity ID

#### Production Environment (`Fabric-Prod-Config`)

1. Create variable group: `Fabric-Prod-Config`
2. Add variables:
   - `FABRIC_WORKSPACE_ID_Production`: Production workspace ID
   - `FABRIC_CAPACITY_ID_Production`: Production capacity ID

**Note**: Mark sensitive values (secrets) with the lock icon.

### 2.3 Create Environments

1. Go to Pipelines → Environments
2. Create three environments:
   - **Dev**: No approvals required
   - **Test**: Optional approval gate
   - **Production**: Approval gate required (recommended)

To add approval gates:
1. Click on the environment
2. Click "Approvals and checks"
3. Add "Approvals" check
4. Add approvers

## Step 3: Configure Workspace IDs

### Get Workspace IDs

You can get workspace IDs using:

```powershell
# Login to Azure
az login

# Get access token
$token = az account get-access-token --resource "https://analysis.windows.net/powerbi/api" --query accessToken -o tsv

# List workspaces
$headers = @{
    "Authorization" = "Bearer $token"
}
$workspaces = Invoke-RestMethod -Uri "https://api.fabric.microsoft.com/v1/workspaces" -Method Get -Headers $headers
$workspaces.value | Select-Object id, displayName | Format-Table
```

### Update Configuration Files

Update the configuration files in `config/environments/`:

1. **dev.json**: Replace `your-dev-workspace-id` with actual workspace ID
2. **test.json**: Replace `your-test-workspace-id` with actual workspace ID
3. **prod.json**: Replace `your-prod-workspace-id` with actual workspace ID

Also update:
- `capacityId`: Your Fabric capacity ID
- `parameters`: Environment-specific parameters (data sources, storage accounts, etc.)

## Step 4: Import Pipelines

### 4.1 Import CI Pipeline

1. Go to Pipelines → Pipelines
2. Click "New pipeline"
3. Select "Azure Repos Git" (or your repository type)
4. Select your repository
5. Choose "Existing Azure Pipelines YAML file"
6. Path: `pipelines/ci-pipeline.yml`
7. Click "Continue" → "Run"

### 4.2 Import CD Pipeline

1. Go to Pipelines → Pipelines
2. Click "New pipeline"
3. Select "Azure Repos Git"
4. Select your repository
5. Choose "Existing Azure Pipelines YAML file"
6. Path: `pipelines/cd-pipeline.yml`
7. Click "Continue" → "Run"

### 4.3 Link Variable Groups

For each pipeline:

1. Click on the pipeline → Edit
2. Click "Variables" → "Variable groups"
3. Link:
   - `Fabric-Common-Config` (for both pipelines)
   - `Fabric-Dev-Config` (for CD pipeline)
   - `Fabric-Test-Config` (for CD pipeline)
   - `Fabric-Prod-Config` (for CD pipeline)

## Step 5: Test the Setup

### 5.1 Test Authentication

Run this script locally to test authentication:

```powershell
.\scripts\Authenticate-Azure.ps1
$token = Get-AzureAccessToken -TenantId "<tenant-id>" -ClientId "<client-id>" -ClientSecret "<secret>"
Write-Host "Token retrieved: $($token.Substring(0, 20))..."
```

### 5.2 Test Export

Test exporting from a workspace:

```powershell
.\scripts\Export-FabricWorkspace.ps1 `
  -WorkspaceId "<workspace-id>" `
  -OutputPath ".\test-export" `
  -TenantId "<tenant-id>" `
  -ClientId "<client-id>" `
  -ClientSecret "<secret>"
```

### 5.3 Test Deployment

Test deploying to Dev environment:

```powershell
.\scripts\Deploy-FabricAssets.ps1 `
  -Environment "Dev" `
  -WorkspaceId "<dev-workspace-id>" `
  -TenantId "<tenant-id>" `
  -ClientId "<client-id>" `
  -ClientSecret "<secret>" `
  -ArtifactPath ".\test-export" `
  -ConfigPath ".\config\environments\dev.json"
```

## Step 6: Configure Branch Policies (Optional)

For production deployments, configure branch policies:

1. Go to Repos → Branches
2. Select `main` branch
3. Click "Branch policies"
4. Enable:
   - Require a minimum number of reviewers
   - Require linked work items
   - Build validation (link CI pipeline)

## Troubleshooting

### Common Issues

#### Authentication Failures

**Error**: "Failed to retrieve access token"

**Solution**:
- Verify Service Principal credentials are correct
- Ensure Service Principal has "Fabric Administrator" role
- Check that the Service Principal is not expired

#### Workspace Access Denied

**Error**: "Failed to access workspace"

**Solution**:
- Verify workspace ID is correct
- Ensure Service Principal has Contributor role on the workspace
- Check workspace permissions in Fabric portal

#### Pipeline Fails on PowerShell Scripts

**Error**: "Script execution failed"

**Solution**:
- Ensure PowerShell 7+ is installed on the agent
- Check script paths are correct
- Verify all required modules are available

### Getting Help

- Check Azure DevOps pipeline logs for detailed error messages
- Review Fabric API documentation: https://learn.microsoft.com/rest/api/fabric/
- Verify Service Principal permissions in Azure Portal

## Next Steps

After setup is complete:

1. **Export existing assets** from your Fabric workspaces
2. **Commit assets to Git** for version control
3. **Run CI pipeline** to validate the setup
4. **Test deployment** to Dev environment
5. **Configure approval gates** for Production

## Step 7: Configure Security Features

After completing the basic setup, configure security and operational features for production use.

### Configure Azure Key Vault

Set up Azure Key Vault for secure secret management:

```powershell
.\scripts\Setup-KeyVault.ps1 `
  -KeyVaultName "fabric-cicd-kv" `
  -ResourceGroupName "fabric-cicd-rg" `
  -ServicePrincipalId "your-sp-app-id" `
  -EnableSoftDelete `
  -EnablePurgeProtection
```

Add secrets to Key Vault:

```powershell
az keyvault secret set `
  --vault-name fabric-cicd-kv `
  --name ClientSecret `
  --value "your-secret-value"

az keyvault secret set `
  --vault-name fabric-cicd-kv `
  --name SqlPassword `
  --value "your-sql-password"
```

Update Azure DevOps to use Key Vault:

1. Go to Pipelines → Library → Variable groups
2. Edit your variable group
3. Add variable: `KeyVaultName` = `fabric-cicd-kv`
4. The pipeline templates will automatically retrieve secrets from Key Vault

### Run Security Scans

Update `config/workspaces.json` with your workspace IDs, then run security scans:

```powershell
.\scripts\Run-SecurityScans.ps1 `
  -TenantId "your-tenant-id" `
  -ClientId "your-client-id" `
  -ClientSecret "your-secret" `
  -ScanLevel "Comprehensive" `
  -ComplianceFramework "All"
```

Review the security reports in the `security-reports/` directory and address any critical or high severity findings.

### Set Up Automated Backups

Configure automated backups for disaster recovery:

```powershell
.\scripts\Setup-AutomatedBackups.ps1 `
  -TenantId "your-tenant-id" `
  -ClientId "your-client-id" `
  -ClientSecret "your-secret" `
  -BackupSchedule "Daily" `
  -RetentionDays 30 `
  -EnableEncryption
```

Schedule backups using Windows Task Scheduler or Azure Automation. The script will create an automated backup script that you can schedule.

### Review Compliance

Run compliance review to check adherence to regulatory frameworks:

```powershell
.\scripts\Review-Compliance.ps1 `
  -TenantId "your-tenant-id" `
  -ClientId "your-client-id" `
  -ClientSecret "your-secret" `
  -ComplianceFrameworks @("SOC2", "ISO27001", "GDPR", "HIPAA")
```

Review the compliance matrix and address any gaps identified in the reports.

For detailed security configuration and best practices, see the Security Guide.

## Security Best Practices

1. Use Azure Key Vault for storing all secrets
2. Rotate Service Principal secrets every 90 days
3. Use least privilege - only grant necessary permissions
4. Enable audit logging for all deployments
5. Review access regularly and remove unused Service Principals
6. Run security scans regularly and address findings promptly
7. Maintain backups and test restore procedures

## Additional Resources

- [Microsoft Fabric Documentation](https://learn.microsoft.com/fabric/)
- [Fabric REST API Reference](https://learn.microsoft.com/rest/api/fabric/)
- [Azure DevOps Pipelines](https://learn.microsoft.com/azure/devops/pipelines/)
- [Azure CLI Documentation](https://learn.microsoft.com/cli/azure/)
