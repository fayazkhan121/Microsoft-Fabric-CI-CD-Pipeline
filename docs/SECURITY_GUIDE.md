# Security Hardening Guide

This guide provides comprehensive security best practices for the Microsoft Fabric CI/CD solution.

## Table of Contents

1. [Authentication & Authorization](#authentication--authorization)
2. [Secret Management](#secret-management)
3. [Network Security](#network-security)
4. [Input Validation](#input-validation)
5. [Audit Logging](#audit-logging)
6. [Compliance](#compliance)
7. [Disaster Recovery](#disaster-recovery)
8. [Security Scanning](#security-scanning)
9. [Incident Response](#incident-response)

## Authentication & Authorization

### Service Principal Best Practices

1. **Use Dedicated Service Principals**
   - Create separate Service Principals for each environment
   - Never share credentials across environments

2. **Least Privilege Principle**
   ```powershell
   # Grant only necessary permissions
   az role assignment create `
     --assignee <sp-id> `
     --role "Fabric Administrator" `
     --scope "/subscriptions/<sub-id>/resourceGroups/<rg-name>"
   ```

3. **Regular Credential Rotation**
   - Rotate secrets every 90 days
   - Use automated rotation scripts
   - Maintain old secrets during transition period

4. **Multi-Factor Authentication**
   - Enable MFA for all human accounts
   - Use managed identities where possible
   - Implement conditional access policies

### Access Control

```powershell
# Review access regularly
az role assignment list --assignee <sp-id>

# Remove unused access
az role assignment delete --assignee <sp-id> --role <role-name>
```

## Secret Management

### Azure Key Vault

1. **Setup Key Vault**
   ```powershell
   # Create Key Vault with proper access policies
   az keyvault create `
     --name fabric-cicd-kv `
     --resource-group fabric-cicd-rg `
     --sku standard `
     --enable-soft-delete `
     --enable-purge-protection
   ```

2. **Store Secrets Securely**
   ```powershell
   # Store secrets in Key Vault
   az keyvault secret set `
     --vault-name fabric-cicd-kv `
     --name ClientSecret `
     --value <secret-value>
   ```

3. **Retrieve Secrets in Pipelines**
   ```yaml
   - task: AzureKeyVault@2
     inputs:
       azureSubscription: 'AzureServiceConnection'
       KeyVaultName: 'fabric-cicd-kv'
       SecretsFilter: 'ClientSecret,SqlPassword'
   ```

4. **Automatic Secret Rotation**
   ```powershell
   # Rotate secrets automatically
   .\scripts\Rotate-Secrets.ps1 `
     -ServicePrincipalId <sp-id> `
     -KeyVaultName fabric-cicd-kv `
     -SecretNames @("ClientSecret")
   ```

### Secret Best Practices

- Never commit secrets to Git
- Use Key Vault for all secrets
- Rotate secrets regularly
- Use separate secrets per environment
- Enable secret versioning
- Never log secrets
- Never pass secrets in URLs
- Never store secrets in code

## Network Security

### Network Isolation

1. **Private Endpoints**
   ```bicep
   // Use private endpoints for Key Vault
   resource keyVaultPrivateEndpoint 'Microsoft.Network/privateEndpoints@2023-05-01' = {
     name: 'kv-pe'
     location: location
     properties: {
       subnet: {
         id: subnetId
       }
       privateLinkServiceConnections: [
         {
           name: 'kv-connection'
           properties: {
             privateLinkServiceId: keyVault.id
             groupIds: ['vault']
           }
         }
       ]
     }
   }
   ```

2. **Network Security Groups**
   - Restrict access to Azure DevOps agents
   - Use IP whitelisting where possible
   - Implement network segmentation

3. **Firewall Rules**
   ```powershell
   # Configure Key Vault firewall
   az keyvault network-rule add `
     --vault-name fabric-cicd-kv `
     --ip-address <allowed-ip>
   ```

## Input Validation

### Validate All Inputs

```powershell
# Use validation script
$validation = .\scripts\Validate-Input.ps1 `
  -Input $workspaceId `
  -InputType "GUID" `
  -Sanitize

if (-not $validation.IsValid) {
    throw "Invalid input: $($validation.Error)"
}
```

### Validation Rules

1. **GUIDs**: Must match UUID format
2. **Paths**: No path traversal (`..`), no dangerous characters
3. **URLs**: Must be valid HTTPS/HTTP URLs
4. **Names**: Alphanumeric, spaces, hyphens, underscores only
5. **Secrets**: 8-1024 characters, never logged

### Sanitization

```powershell
# Sanitize user input
$sanitized = Remove-DangerousCharacters -Value $userInput
```

## Audit Logging

### Enable Comprehensive Logging

1. **Azure Monitor**
   ```powershell
   # Enable diagnostic settings
   az monitor diagnostic-settings create `
     --name fabric-cicd-logs `
     --resource <resource-id> `
     --logs '[{"category":"Administrative","enabled":true}]' `
     --workspace <log-analytics-workspace-id>
   ```

2. **Deployment History**
   - All deployments logged automatically
   - Includes: timestamp, version, environment, status
   - Stored in `deployment-history/` directory

3. **Security Events**
   - Failed authentication attempts
   - Access denied events
   - Secret access events
   - Configuration changes

### Log Retention

- **Production**: 365 days
- **Test**: 90 days
- **Dev**: 30 days

## Compliance

### Compliance Frameworks

1. **SOC 2**
   ```powershell
   # Run SOC2 compliance scan
   .\scripts\Security-ScanFabric.ps1 `
     -WorkspaceId <workspace-id> `
     -ComplianceFramework "SOC2"
   ```

2. **ISO 27001**
   - Access control validation
   - Encryption verification
   - Audit logging requirements

3. **GDPR**
   - Data residency checks
   - Data retention policies
   - Right to deletion

4. **HIPAA**
   - PHI protection
   - Access controls
   - Audit trails

### Compliance Validation

Run regular compliance scans:

```powershell
# Comprehensive compliance scan
.\scripts\Security-ScanFabric.ps1 `
  -WorkspaceId <workspace-id> `
  -ScanLevel "Comprehensive" `
  -ComplianceFramework "All"
```

## Disaster Recovery

### Backup Strategy

1. **Regular Backups**
   ```powershell
   # Create full backup
   .\scripts\Backup-FabricWorkspace.ps1 `
     -WorkspaceId <workspace-id> `
     -BackupPath ".\backups" `
     -EncryptBackup `
     -CompressionLevel "Optimal"
   ```

2. **Backup Schedule**
   - **Production**: Daily backups, 30-day retention
   - **Test**: Weekly backups, 14-day retention
   - **Dev**: On-demand backups

3. **Backup Storage**
   - Store in separate Azure Storage Account
   - Enable geo-redundancy
   - Encrypt backups at rest

### Recovery Procedures

1. **Test Restores**
   - Test restore procedures monthly
   - Document recovery time objectives (RTO)
   - Document recovery point objectives (RPO)

2. **Disaster Recovery Plan**
   - Document recovery procedures
   - Maintain runbooks
   - Regular DR drills

## Security Scanning

### Automated Security Scans

1. **Pre-Deployment Scanning**
   ```yaml
   - task: PowerShell@2
     displayName: 'Security Scan'
     inputs:
       targetType: 'filePath'
       filePath: 'scripts/Security-ScanFabric.ps1'
       arguments: >
         -WorkspaceId "$(FABRIC_WORKSPACE_ID)"
         -ScanLevel "Comprehensive"
   ```

2. **Regular Security Audits**
   - Weekly automated scans
   - Monthly comprehensive audits
   - Quarterly penetration testing

3. **Vulnerability Management**
   - Track and remediate findings
   - Prioritize by severity
   - Document remediation steps

## Incident Response

### Incident Response Plan

1. **Detection**
   - Monitor security events
   - Set up alerts for anomalies
   - Regular security reviews

2. **Response**
   - Immediate containment
   - Evidence collection
   - Impact assessment

3. **Recovery**
   - Restore from backups
   - Validate system integrity
   - Resume normal operations

4. **Post-Incident**
   - Root cause analysis
   - Update security controls
   - Document lessons learned

### Security Alerts

Configure alerts for:
- Failed authentication attempts
- Unauthorized access
- Secret access anomalies
- Configuration changes
- Deployment failures

## Security Checklist

### Initial Setup
- [ ] Create dedicated Service Principals per environment
- [ ] Configure Azure Key Vault
- [ ] Enable audit logging
- [ ] Set up network security
- [ ] Configure backup strategy
- [ ] Enable security scanning

### Ongoing Maintenance
- [ ] Rotate secrets every 90 days
- [ ] Review access permissions monthly
- [ ] Run security scans weekly
- [ ] Update security documentation
- [ ] Test disaster recovery quarterly
- [ ] Review compliance status monthly

### Before Production
- [ ] Complete security scan with no critical findings
- [ ] Verify all secrets in Key Vault
- [ ] Enable comprehensive logging
- [ ] Test backup and restore
- [ ] Document security procedures
- [ ] Train team on security practices

## Additional Resources

- [Azure Security Best Practices](https://learn.microsoft.com/azure/security/fundamentals/best-practices-and-patterns)
- [Key Vault Security](https://learn.microsoft.com/azure/key-vault/general/security-features)
- [Azure DevOps Security](https://learn.microsoft.com/azure/devops/organizations/security/)
- [Fabric Security](https://learn.microsoft.com/fabric/security/)
