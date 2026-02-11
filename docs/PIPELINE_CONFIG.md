# Pipeline Configuration Guide

This guide explains how to customize and configure the CI/CD pipelines for your specific needs.

## Pipeline Overview

### CI Pipeline (`ci-pipeline.yml`)

The CI pipeline runs on every push to `main` or `develop` branches and:
1. Validates code and configuration
2. Exports Fabric assets from source workspace
3. Creates deployment artifacts

### CD Pipeline (`cd-pipeline.yml`)

The CD pipeline deploys artifacts to environments:
1. Dev (automatic)
2. Test (with optional approval)
3. Production (with approval required)

## Customizing Pipelines

### Adding New Stages

To add a new stage to the CI pipeline:

```yaml
- stage: YourNewStage
  displayName: 'Your Stage Name'
  dependsOn: Build
  condition: succeeded()
  jobs:
    - job: YourJob
      displayName: 'Your Job'
      steps:
        - task: PowerShell@2
          displayName: 'Your Task'
          inputs:
            targetType: 'inline'
            script: |
              Write-Host "Your script here"
```

### Adding Environment-Specific Variables

To add environment-specific variables:

1. **In Variable Groups**: Add variables to `Fabric-Dev-Config`, `Fabric-Test-Config`, or `Fabric-Prod-Config`

2. **In Pipeline**: Reference them using:
   ```yaml
   variables:
     - group: 'Fabric-Dev-Config'
   ```

3. **In Scripts**: Access via `$(VARIABLE_NAME)`

### Customizing Deployment Steps

Edit `pipelines/templates/fabric-deploy-template.yml` to:
- Add pre-deployment steps
- Modify deployment logic
- Add post-deployment validation
- Include custom notifications

### Adding Approval Gates

In Azure DevOps:
1. Go to Pipelines → Environments
2. Select environment (e.g., "Production")
3. Click "Approvals and checks"
4. Add "Approvals" check
5. Configure approvers and timeout

## Parameter Configuration

### CI Pipeline Parameters

Currently, the CI pipeline doesn't use parameters, but you can add them:

```yaml
parameters:
  - name: sourceWorkspace
    displayName: 'Source Workspace'
    type: string
    default: 'Dev'
```

### CD Pipeline Parameters

The CD pipeline supports:
- `environment`: Target environment (Dev, Test, Production, All)
- `artifactVersion`: Version of artifacts to deploy (default: latest)

To run with parameters:
```yaml
# In pipeline run dialog
environment: Production
artifactVersion: 123
```

## Branch Strategy

### Recommended Branching

```
main (Production)
  └── develop (Dev/Test)
      └── feature/* (Feature branches)
```

### Pipeline Triggers

Current triggers:
- **CI**: Triggers on push to `main` or `develop`
- **CD**: Manual trigger only

To add automatic CD trigger:

```yaml
# In cd-pipeline.yml
resources:
  pipelines:
    - pipeline: CI
      source: 'CI-Pipeline-Name'
      trigger:
        branches:
          include:
            - main
```

## Environment Configuration

### Environment-Specific Settings

Each environment has a JSON configuration file:
- `config/environments/dev.json`
- `config/environments/test.json`
- `config/environments/prod.json`

### Parameter Replacement

Parameters in configuration files are automatically replaced during deployment:

```json
{
  "parameters": {
    "dataSource": "dev-server.database.windows.net"
  }
}
```

In your pipeline definitions, use `{dataSource}` which will be replaced with the value from the environment config.

## Artifact Management

### Artifact Structure

Deployment artifacts are structured as:
```
deployment-package/
├── lakehouses/
├── pipelines/
├── notebooks/
├── semanticmodels/
├── scripts/
└── config/
```

### Versioning

Artifacts are versioned by build number. To use a specific version:
1. Run CD pipeline manually
2. Select `artifactVersion` parameter
3. Enter build number (e.g., `123`)

## Advanced Configuration

### Using Azure Key Vault

To use Azure Key Vault for secrets:

1. **Create Key Vault**:
   ```powershell
   az keyvault create --name "fabric-cicd-kv" --resource-group "your-rg"
   ```

2. **Add Secrets**:
   ```powershell
   az keyvault secret set --vault-name "fabric-cicd-kv" --name "ClientSecret" --value "your-secret"
   ```

3. **In Pipeline**:
   ```yaml
   - task: AzureKeyVault@2
     inputs:
       azureSubscription: 'AzureServiceConnection'
       KeyVaultName: 'fabric-cicd-kv'
       SecretsFilter: 'ClientSecret'
   ```

### Custom Validation

Add custom validation steps:

```yaml
- task: PowerShell@2
  displayName: 'Custom Validation'
  inputs:
    targetType: 'filePath'
    filePath: '$(Pipeline.Workspace)/deployment-package/scripts/Custom-Validation.ps1'
```

### Notifications

Add notifications for deployment status:

```yaml
- task: TeamsNotification@0
  displayName: 'Send Teams Notification'
  inputs:
    webhookUri: '$(TeamsWebhookUri)'
    message: 'Deployment to ${{ parameters.environment }} completed'
```

## Performance Optimization

### Parallel Execution

Run jobs in parallel:

```yaml
jobs:
  - job: Job1
    # ...
  - job: Job2
    # ...
  - job: Job3
    dependsOn: [Job1, Job2]
```

### Caching

Cache dependencies:

```yaml
- task: Cache@2
  inputs:
    key: 'npm | "$(Agent.OS)" | package-lock.json'
    path: 'node_modules'
```

## Monitoring and Logging

### Pipeline Logs

View logs in Azure DevOps:
- Pipelines → Runs → Select run → View logs

### Custom Logging

Add custom logging in scripts:

```powershell
Write-Host "##[section]Starting deployment"
Write-Host "##[command]Deploying assets..."
Write-Host "##[error]Deployment failed"
```

### Metrics

Track deployment metrics:
- Deployment frequency
- Lead time
- Mean time to recovery
- Change failure rate

## Troubleshooting Pipeline Issues

### Common Issues

1. **Variable Not Found**
   - Check variable group is linked
   - Verify variable name spelling
   - Ensure variable is marked as available to all pipelines

2. **Authentication Failures**
   - Verify service connection is valid
   - Check Service Principal credentials
   - Ensure permissions are granted

3. **Script Execution Errors**
   - Check PowerShell version
   - Verify script paths
   - Review error messages in logs

### Debug Mode

Enable debug logging:

```yaml
variables:
  system.debug: true
```

## Best Practices

1. **Use Templates**: Reuse common steps via templates
2. **Version Control**: Keep all pipeline code in Git
3. **Test First**: Test changes in Dev before Production
4. **Documentation**: Document custom configurations
5. **Security**: Use Key Vault for secrets
6. **Monitoring**: Set up alerts for failed deployments

## Examples

### Example: Multi-Region Deployment

```yaml
- stage: DeployToRegion1
  jobs:
    - template: templates/fabric-deploy-template.yml
      parameters:
        environment: 'Production'
        region: 'East US'
        
- stage: DeployToRegion2
  jobs:
    - template: templates/fabric-deploy-template.yml
      parameters:
        environment: 'Production'
        region: 'West Europe'
```

### Example: Conditional Deployment

```yaml
- stage: Deploy
  condition: and(succeeded(), eq(variables['Build.SourceBranch'], 'refs/heads/main'))
  jobs:
    - template: templates/fabric-deploy-template.yml
```
