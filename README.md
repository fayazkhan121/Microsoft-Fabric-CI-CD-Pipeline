# Microsoft Fabric CI/CD Pipeline

A complete CI/CD solution for deploying Microsoft Fabric assets using Azure DevOps pipelines. This solution provides enterprise-grade automation, security, and compliance features for managing Fabric workspaces, lakehouses, data pipelines, notebooks, and other Fabric assets.

## Overview

This solution enables automated deployment of Microsoft Fabric assets across multiple environments with comprehensive security, monitoring, and compliance features. It supports advanced deployment strategies, automated testing, disaster recovery, and full audit logging.

### Key Features

- Automated deployment of Fabric Workspaces, Lakehouses, Data Pipelines, Notebooks, Warehouses, Dataflows, and Semantic Models
- Advanced deployment strategies including Blue-Green, Canary, Rolling, and Standard deployments
- Environment-based parameterization for Dev, Test, and Production environments
- Azure DevOps YAML pipelines with reusable templates
- Fabric API automation using PowerShell and Azure CLI
- Version control and artifact promotion workflows
- Rollback capabilities with automatic and manual rollback support
- Azure Key Vault integration for secure secret management
- Comprehensive monitoring and alerting with real-time health checks
- Automated testing with multiple test suites
- Infrastructure as Code with Bicep templates
- Deployment history and audit logging for compliance
- Security scanning with compliance validation (SOC2, ISO27001, GDPR, HIPAA)
- Automated secret rotation with Key Vault integration
- Input validation and sanitization to prevent injection attacks
- Disaster recovery with automated backups and restore procedures
- Security-hardened pipelines with pre/post-deployment security scans

## Project Structure

```
.
├── pipelines/
│   ├── ci-pipeline.yml              # Continuous Integration pipeline
│   ├── cd-pipeline.yml              # Continuous Deployment pipeline
│   ├── cd-advanced-pipeline.yml     # Advanced CD pipeline with multiple strategies
│   ├── ci-secure-pipeline.yml       # Security-hardened CI pipeline
│   └── templates/
│       ├── fabric-deploy-template.yml
│       ├── fabric-advanced-deploy-template.yml
│       ├── fabric-secure-deploy-template.yml
│       └── fabric-validate-template.yml
├── scripts/
│   ├── Deploy-FabricAssets.ps1      # Main deployment script
│   ├── Export-FabricWorkspace.ps1   # Export workspace assets
│   ├── Import-FabricAssets.ps1      # Import assets to workspace
│   ├── Authenticate-Azure.ps1       # Azure authentication helper
│   ├── Rollback-FabricDeployment.ps1
│   ├── Get-KeyVaultSecrets.ps1
│   ├── Test-FabricDeployment.ps1
│   ├── Monitor-FabricDeployment.ps1
│   ├── Security-ScanFabric.ps1
│   ├── Backup-FabricWorkspace.ps1
│   ├── Setup-KeyVault.ps1
│   ├── Run-SecurityScans.ps1
│   ├── Setup-AutomatedBackups.ps1
│   └── Review-Compliance.ps1
├── config/
│   ├── environments/
│   │   ├── dev.json
│   │   ├── test.json
│   │   └── prod.json
│   ├── fabric-config.json
│   └── workspaces.json
├── infrastructure/
│   └── main.bicep                   # Infrastructure as Code template
└── docs/
    ├── SETUP.md                     # Complete setup guide
    ├── PIPELINE_CONFIG.md           # Pipeline customization guide
    ├── FABRIC_API.md                # API reference and examples
    └── SECURITY_GUIDE.md            # Security hardening guide
```

## Quick Start

### Prerequisites

- Azure DevOps Organization with a project
- Azure Service Principal with Fabric Admin permissions
- Microsoft Fabric Workspaces created for each environment
- Azure CLI installed and configured
- PowerShell 7+ installed

### Basic Setup

1. Create Service Principal:
   ```powershell
   az ad sp create-for-rbac --name "Fabric-CICD-SP" --role "Fabric Administrator"
   ```

2. Configure Azure DevOps Variables:
   - Create Variable Groups: `Fabric-Dev-Config`, `Fabric-Test-Config`, `Fabric-Prod-Config`
   - Add variables: `AZURE_CLIENT_ID`, `AZURE_CLIENT_SECRET`, `AZURE_TENANT_ID`, `FABRIC_WORKSPACE_ID`, `FABRIC_CAPACITY_ID`

3. Create Azure DevOps Environments:
   - Create: `Dev`, `Test`, `Production`
   - Add approval gates for `Production` if needed

4. Import Pipelines:
   - Import `pipelines/ci-pipeline.yml` as CI pipeline
   - Import `pipelines/cd-pipeline.yml` as CD pipeline

For detailed setup instructions, see [Setup Guide](docs/SETUP.md).

## Documentation

- [Setup Guide](docs/SETUP.md) - Complete setup instructions including security features
- [Pipeline Configuration](docs/PIPELINE_CONFIG.md) - Pipeline customization guide
- [Fabric API Reference](docs/FABRIC_API.md) - API usage examples and best practices
- [Security Guide](docs/SECURITY_GUIDE.md) - Security hardening and compliance guide

## Configuration

### Environment Configuration

Each environment has its own JSON configuration file in `config/environments/`:

```json
{
  "workspaceId": "your-workspace-id",
  "capacityId": "your-capacity-id",
  "region": "East US 2",
  "parameters": {
    "dataSource": "your-data-source",
    "storageAccount": "your-storage-account"
  }
}
```

### Pipeline Variables

Configure these in Azure DevOps Variable Groups:

| Variable | Description | Example |
|----------|-------------|---------|
| `AZURE_CLIENT_ID` | Service Principal Client ID | `12345678-1234-1234-1234-123456789012` |
| `AZURE_CLIENT_SECRET` | Service Principal Secret | `***` (secret) |
| `AZURE_TENANT_ID` | Azure AD Tenant ID | `87654321-4321-4321-4321-210987654321` |
| `FABRIC_WORKSPACE_ID` | Fabric Workspace ID | `workspace-guid` |
| `FABRIC_CAPACITY_ID` | Fabric Capacity ID | `capacity-guid` |

## Workflow

### CI Pipeline (Continuous Integration)

1. Trigger: On push to `main` or `develop` branches
2. Steps:
   - Validate code quality
   - Export Fabric assets
   - Run tests
   - Create deployment artifacts

### CD Pipeline (Continuous Deployment)

1. Trigger: Manual or after successful CI
2. Steps:
   - Deploy to Dev (automatic)
   - Deploy to Test (after approval)
   - Deploy to Production (after approval)

## Scripts

### Deploy-FabricAssets.ps1

Main deployment script that handles authentication, asset import, parameter replacement, and deployment validation.

### Export-FabricWorkspace.ps1

Exports all Fabric assets from a workspace for version control.

### Import-FabricAssets.ps1

Imports Fabric assets into a target workspace.

## Best Practices

1. **Branching Strategy**
   - `main` → Production
   - `develop` → Dev/Test
   - Feature branches → Development

2. **Version Control**
   - Export Fabric assets regularly
   - Commit changes to Git
   - Tag releases for production deployments

3. **Security**
   - Use Azure Key Vault for secrets
   - Rotate service principal credentials regularly
   - Use least privilege principles

4. **Testing**
   - Validate deployments in Dev first
   - Use Test environment for UAT
   - Only deploy to Production after approval

## Contributing

1. Create a feature branch
2. Make your changes
3. Test in Dev environment
4. Submit a pull request

## License

This project is provided as-is for use with Microsoft Fabric deployments.

## Resources

- [Microsoft Fabric Documentation](https://learn.microsoft.com/fabric/)
- [Fabric REST API](https://learn.microsoft.com/rest/api/fabric/)
- [Azure DevOps Pipelines](https://learn.microsoft.com/azure/devops/pipelines/)
