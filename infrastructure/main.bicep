// Infrastructure as Code for Microsoft Fabric CI/CD
// This Bicep template creates the necessary Azure resources

@description('Name of the resource group')
param resourceGroupName string = 'fabric-cicd-rg'

@description('Location for all resources')
param location string = resourceGroup().location

@description('Service Principal name')
param servicePrincipalName string = 'Fabric-CICD-SP'

@description('Key Vault name')
param keyVaultName string = 'fabric-cicd-kv'

@description('Enable Key Vault')
param enableKeyVault bool = true

// Key Vault for secrets
resource keyVault 'Microsoft.KeyVault/vaults@2023-02-01' = if (enableKeyVault) {
  name: keyVaultName
  location: location
  properties: {
    tenantId: subscription().tenantId
    sku: {
      family: 'A'
      name: 'standard'
    }
    accessPolicies: []
    enabledForDeployment: false
    enabledForTemplateDeployment: true
    enableSoftDelete: true
    softDeleteRetentionInDays: 7
    enableRbacAuthorization: true
  }
}

// Key Vault secrets (example - in production, add secrets via Azure Portal or separate process)
resource clientSecret 'Microsoft.KeyVault/vaults/secrets@2023-02-01' = if (enableKeyVault) {
  parent: keyVault
  name: 'ClientSecret'
  properties: {
    value: 'PLACEHOLDER_REPLACE_WITH_ACTUAL_SECRET'
  }
}

// Storage Account for deployment artifacts
resource storageAccount 'Microsoft.Storage/storageAccounts@2023-01-01' = {
  name: 'fabriccicd${uniqueString(resourceGroup().id)}'
  location: location
  kind: 'StorageV2'
  sku: {
    name: 'Standard_LRS'
  }
  properties: {
    supportsHttpsTrafficOnly: true
    minimumTlsVersion: 'TLS1_2'
  }
}

// Container for deployment artifacts
resource artifactsContainer 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-01-01' = {
  parent: storageAccount::blobServices
  name: 'deployment-artifacts'
  properties: {
    publicAccess: 'None'
  }
}

// Log Analytics Workspace for monitoring
resource logAnalyticsWorkspace 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: 'fabric-cicd-logs-${uniqueString(resourceGroup().id)}'
  location: location
  properties: {
    sku: {
      name: 'PerGB2018'
    }
    retentionInDays: 30
  }
}

// Application Insights for monitoring
resource applicationInsights 'Microsoft.Insights/components@2020-02-02' = {
  name: 'fabric-cicd-insights-${uniqueString(resourceGroup().id)}'
  location: location
  kind: 'web'
  properties: {
    Application_Type: 'web'
    WorkspaceResourceId: logAnalyticsWorkspace.id
  }
}

// Outputs
output keyVaultName string = keyVault.name
output keyVaultUri string = keyVault.properties.vaultUri
output storageAccountName string = storageAccount.name
output logAnalyticsWorkspaceId string = logAnalyticsWorkspace.id
output applicationInsightsInstrumentationKey string = applicationInsights.properties.InstrumentationKey
