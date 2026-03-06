// ============================================================================
// MODULE: egress.bicep
// Phase 1 — Egress Control + Bastion
// - NAT Gateway (DEV) OR Azure Firewall (strict egress control)
// - Route table 0.0.0.0/0 -> Firewall private IP
// - Route table association to api/web/func subnets
// - Azure Bastion
// ============================================================================

targetScope = 'resourceGroup'

@description('Environment identifier')
@allowed(['dev', 'uat', 'prd'])
param environment string

@description('Primary location')
param location string

@description('Tags')
param tags object

@description('VNet name (used for subnet updates)')
param vnetName string

@description('Subnet IDs from networking module')
param subnetIds object

@description('Subnet CIDR prefixes from networking module (required for explicit subnet updates)')
param subnetPrefixes object

@description('NSG IDs from networking module (required for explicit subnet updates)')
param nsgIds object

@description('Egress mode')
@allowed(['nat', 'firewall'])
param egressMode string = 'nat'

@description('Firewall policy tier')
@allowed(['Basic', 'Standard', 'Premium'])
param firewallPolicyTier string = 'Basic'

@description('Allowed outbound FQDNs (optional)')
param allowedFqdns array = []

// NAT Gateway is created in networking.bicep to avoid VNet race condition.

// ============================================================================
// Azure Firewall (for strict egress control)
// ============================================================================
resource firewallPublicIp 'Microsoft.Network/publicIPAddresses@2023-11-01' = if (egressMode == 'firewall') {
  name: 'pip-afw-gct-${environment}-001'
  location: location
  tags: tags
  sku: { name: 'Standard' }
  properties: {
    publicIPAllocationMethod: 'Static'
  }
}

resource firewallPolicy 'Microsoft.Network/firewallPolicies@2023-11-01' = if (egressMode == 'firewall') {
  name: 'afwp-gct-${environment}-001'
  location: location
  tags: tags
  properties: {
    sku: {
      tier: firewallPolicyTier
    }
  }
}

resource firewall 'Microsoft.Network/azureFirewalls@2023-11-01' = if (egressMode == 'firewall') {
  name: 'afw-gct-${environment}-001'
  location: location
  tags: tags
  properties: {
    sku: {
      name: 'AZFW_VNet'
      tier: firewallPolicyTier
    }
    firewallPolicy: {
      id: firewallPolicy.id
    }
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: {
          subnet: { id: subnetIds.firewall }
          publicIPAddress: { id: firewallPublicIp.id }
        }
      }
    ]
  }
  dependsOn: [
    firewallPolicy
  ]
}

// Optional application rule collection group for allowed FQDNs
resource ruleCollectionGroup 'Microsoft.Network/firewallPolicies/ruleCollectionGroups@2023-11-01' = if (egressMode == 'firewall' && length(allowedFqdns) > 0) {
  parent: firewallPolicy
  name: 'rcg-app-${environment}-001'
  properties: {
    priority: 200
    ruleCollections: [
      {
        name: 'app-allow'
        priority: 200
        ruleCollectionType: 'FirewallPolicyFilterRuleCollection'
        action: { type: 'Allow' }
        rules: [
          {
            name: 'allow-external-apis'
            ruleType: 'ApplicationRule'
            sourceAddresses: [ '*' ]
            protocols: [
              { protocolType: 'Https', port: 443 }
            ]
            targetFqdns: allowedFqdns
          }
        ]
      }
    ]
  }
  dependsOn: [
    firewall
  ]
}

// ============================================================================
// Route table for firewall egress (0.0.0.0/0 -> firewall private IP)
// ============================================================================
resource routeTableCompute 'Microsoft.Network/routeTables@2023-11-01' = if (egressMode == 'firewall') {
  name: 'rt-compute-gct-${environment}-001'
  location: location
  tags: tags
  properties: {
    disableBgpRoutePropagation: false
    routes: [
      {
        name: 'default-to-firewall'
        properties: {
          addressPrefix: '0.0.0.0/0'
          nextHopType: 'VirtualAppliance'
          nextHopIpAddress: firewall.properties.ipConfigurations[0].properties.privateIPAddress
        }
      }
    ]
  }
  dependsOn: [
    firewall
  ]
}

// ============================================================================
// Subnet updates — explicit property rebuild (no union/existing self-reference)
// Fixes circular dependency: union(existing.properties,...) caused ARM to read
// and write the same resource in the same deployment, creating a cycle.
// Properties are reconstructed from the passed-in subnetPrefixes and nsgIds.
// ============================================================================

// Firewall mode: associate routeTable on api / web / func subnets
resource snetApiUdrUpdate 'Microsoft.Network/virtualNetworks/subnets@2023-11-01' = if (egressMode == 'firewall') {
  name: '${vnetName}/snet-api-gct-${environment}-001'
  properties: {
    addressPrefix: subnetPrefixes.api
    networkSecurityGroup: { id: nsgIds.api }
    routeTable: { id: routeTableCompute.id }
  }
  dependsOn: [routeTableCompute]
}

resource snetWebUdrUpdate 'Microsoft.Network/virtualNetworks/subnets@2023-11-01' = if (egressMode == 'firewall') {
  name: '${vnetName}/snet-web-gct-${environment}-001'
  properties: {
    addressPrefix: subnetPrefixes.web
    networkSecurityGroup: { id: nsgIds.web }
    delegations: [
      {
        name: 'delegation-web'
        properties: { serviceName: 'Microsoft.Web/serverFarms' }
      }
    ]
    routeTable: { id: routeTableCompute.id }
  }
  dependsOn: [routeTableCompute]
}

resource snetFuncUdrUpdate 'Microsoft.Network/virtualNetworks/subnets@2023-11-01' = if (egressMode == 'firewall') {
  name: '${vnetName}/snet-func-gct-${environment}-001'
  properties: {
    addressPrefix: subnetPrefixes.func
    networkSecurityGroup: { id: nsgIds.func }
    delegations: [
      {
        name: 'delegation-func'
        properties: { serviceName: 'Microsoft.Web/serverFarms' }
      }
    ]
    routeTable: { id: routeTableCompute.id }
  }
  dependsOn: [routeTableCompute]
}

// ============================================================================
// Azure Bastion
// ============================================================================
resource bastionPublicIp 'Microsoft.Network/publicIPAddresses@2023-11-01' = {
  name: 'pip-bastion-gct-${environment}-001'
  location: location
  tags: tags
  sku: { name: 'Standard' }
  properties: {
    publicIPAllocationMethod: 'Static'
  }
}

resource bastionHost 'Microsoft.Network/bastionHosts@2023-11-01' = {
  name: 'bastion-gct-${environment}-001'
  location: location
  tags: tags
  properties: {
    ipConfigurations: [
      {
        name: 'bastion-ipconfig'
        properties: {
          subnet: { id: subnetIds.bastion }
          publicIPAddress: { id: bastionPublicIp.id }
        }
      }
    ]
  }
}

// ============================================================================
// OUTPUTS
// ============================================================================
output firewallPrivateIp string = (egressMode == 'firewall') ? firewall.properties.ipConfigurations[0].properties.privateIPAddress : ''
output firewallPublicIp string = (egressMode == 'firewall') ? firewallPublicIp.properties.ipAddress : ''
output natGatewayId string = ''  // NAT GW is in networking.bicep
output routeTableId string = (egressMode == 'firewall') ? routeTableCompute.id : ''
output bastionId string = bastionHost.id
