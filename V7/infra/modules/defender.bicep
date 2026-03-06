// ============================================================================
// MODULE: defender.bicep
// Phase 4 — Governance Guardrails
// Addresses: Gap #17 (Microsoft Defender for Cloud)
// Note: Microsoft.Security resources require subscription scope
// Requires: Security Admin or Owner at subscription level
// ============================================================================

targetScope = 'subscription'

// ============================================================================
// MICROSOFT DEFENDER — Gap #17
// ============================================================================

// Defender for App Service
resource defenderAppService 'Microsoft.Security/pricings@2024-01-01' = {
  name: 'AppServices'
  properties: {
    pricingTier: 'Standard'
  }
}

// Defender for SQL
resource defenderSql 'Microsoft.Security/pricings@2024-01-01' = {
  name: 'SqlServers'
  properties: {
    pricingTier: 'Standard'
  }
}

// Defender for Storage
resource defenderStorage 'Microsoft.Security/pricings@2024-01-01' = {
  name: 'StorageAccounts'
  properties: {
    pricingTier: 'Standard'
  }
}

// Defender for Key Vault
resource defenderKeyVault 'Microsoft.Security/pricings@2024-01-01' = {
  name: 'KeyVaults'
  properties: {
    pricingTier: 'Standard'
  }
}

// Security contact
resource securityContact 'Microsoft.Security/securityContacts@2020-01-01-preview' = {
  name: 'default'
  properties: {
    emails: 'gct-security-alerts@fulcrumdigital.com'
    notificationsByRole: {
      state: 'On'
      roles: ['Owner', 'Contributor']
    }
    alertNotifications: {
      state: 'On'
      minimalSeverity: 'Medium'
    }
  }
}
