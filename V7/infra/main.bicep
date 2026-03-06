targetScope = 'resourceGroup'

// ============================================================================
// main.bicep (phase toggles + env-driven CIDRs)
// ============================================================================

@description('Environment identifier')
@allowed([
  'dev'
  'uat'
  'prd'
])
param environment string

@description('Primary location')
param location string

@description('Tags')
param tags object

// ---------------------------------------------------------------------------
// Phase toggles
// ---------------------------------------------------------------------------
param enablePhase1 bool = true
param enablePhase2 bool = true
param enablePhase3 bool = true
param enablePhase4 bool = false
param enablePolicyAssignments bool = false   // Requires Resource Policy Contributor or Owner role
param enableDefender bool = false            // Requires Security Admin or Owner at subscription scope

// Derived phase flags (prevents invalid combinations)
var doPhase1 = enablePhase1
var doPhase2 = enablePhase2 && doPhase1
var doPhase3 = enablePhase3 && doPhase2
var doPhase4 = enablePhase4

// ---------------------------------------------------------------------------
// Network CIDRs (REQUIRED for UAT/PRD correctness)
// ---------------------------------------------------------------------------
@description('VNet address prefix (example: 10.110.232.0/22)')
param vnetAddressPrefix string

@description('Subnet prefixes object. Must be inside the vnetAddressPrefix.')
param subnetPrefixes object
// Expected keys:
// api, apim, web, func, data, keyvault, firewall, bastion

// ---------------------------------------------------------------------------
// Optional hub peering / DDoS
// ---------------------------------------------------------------------------
param hubVnetId string = ''
param enableDdosProtection bool = false

// ---------------------------------------------------------------------------
// Egress
// ---------------------------------------------------------------------------
@allowed([
  'nat'
  'firewall'
])
param egressMode string = 'nat'

@allowed([
  'Basic'
  'Standard'
  'Premium'
])
param firewallPolicyTier string = 'Standard'

param allowedEgressFqdns array = []

// ---------------------------------------------------------------------------
// WAF
// ---------------------------------------------------------------------------

@description('Enable Front Door Premium Private Link to APIM origin (required when APIM is Internal + publicNetworkAccess Disabled)')
param enablePrivateLinkToOrigin bool = true

@description('Private Link location for the origin (usually same region as APIM)')
param privateLinkLocation string = location

@description('Private Link request message shown during approval')
param privateLinkRequestMessage string = 'Azure Front Door private connectivity request'

@allowed([
  'Detection'
  'Prevention'
])
param wafMode string = 'Detection'

@description('Enable Bot Protection in WAF (Bot Manager ruleset)')
param enableBotProtection bool = true

@description('Optional allowlist for Stripe webhook source IPs/CIDRs (applies in WAF custom rule)')
param stripeWebhookAllowedIpCidrs array = []

// ---------------------------------------------------------------------------
// App Service Plan SKUs (overridable to work around regional quota limits)
// Dev default: P1v2/PremiumV2 avoids Standard quota; Prod always uses P1v3/EP2.
// ---------------------------------------------------------------------------
@description('Web App Service Plan SKU name for non-prod environments (e.g. S1, P1v2)')
param webAspSkuName string = 'S1'

@description('Web App Service Plan SKU tier for non-prod environments (e.g. Standard, PremiumV2)')
param webAspSkuTier string = 'Standard'

@description('Function App Service Plan SKU name for non-prod environments (e.g. EP1, P1v2)')
param funcAspSkuName string = 'EP1'

@description('Function App Service Plan SKU tier for non-prod environments (e.g. ElasticPremium, PremiumV2)')
param funcAspSkuTier string = 'ElasticPremium'

// ---------------------------------------------------------------------------
// SQL / Storage
// ---------------------------------------------------------------------------
param sqlAdminLogin string = 'gctadmin'

@secure()
param sqlAdminPassword string

param sqlAadAdminObjectId string
param sqlAadAdminName string

param sqlSkuName string = 'S0'
param sqlSkuTier string = 'Standard'

@allowed([
  'LRS'
  'ZRS'
  'GZRS'
  'RAGZRS'
])
param storageRedundancy string = 'LRS'

// ============================================================================
// Phase 1
// ============================================================================
module identityModule 'modules/identity.bicep' = if (doPhase1) {
  name: 'deploy-identity'
  params: {
    environment: environment
    location: location
    tags: tags
  }
}

module networkingModule 'modules/networking.bicep' = if (doPhase1) {
  name: 'deploy-networking'
  params: {
    environment: environment
    location: location
    tags: tags
    hubVnetId: hubVnetId
    enableDdosProtection: enableDdosProtection
    vnetAddressPrefix: vnetAddressPrefix
    subnetPrefixes: subnetPrefixes
    egressMode: egressMode
  }
}

module egressModule 'modules/egress.bicep' = if (doPhase1) {
  name: 'deploy-egress'
  params: {
    environment: environment
    location: location
    tags: tags
    vnetName: networkingModule.outputs.vnetName
    subnetIds: networkingModule.outputs.subnetIds
    subnetPrefixes: subnetPrefixes
    nsgIds: networkingModule.outputs.nsgIds
    egressMode: egressMode
    firewallPolicyTier: firewallPolicyTier
    allowedFqdns: allowedEgressFqdns
  }
  dependsOn: [
    networkingModule
  ]
}

module dnsModule 'modules/dns.bicep' = if (doPhase1) {
  name: 'deploy-dns'
  params: {
    vnetId: networkingModule.outputs.vnetId
    tags: tags
  }
  dependsOn: [
    networkingModule
  ]
}

// ============================================================================
// Phase 2
// ============================================================================
module dataModule 'modules/data.bicep' = if (doPhase2) {
  name: 'deploy-data'
  params: {
    environment: environment
    location: location
    tags: tags

    sqlAdminLogin: sqlAdminLogin
    sqlAdminPassword: sqlAdminPassword
    sqlAadAdminObjectId: sqlAadAdminObjectId
    sqlAadAdminName: sqlAadAdminName

    dataSubnetId: networkingModule.outputs.subnetIds.data
    keyVaultSubnetId: networkingModule.outputs.subnetIds.keyvault

    dnsZoneIds: dnsModule.outputs.zoneIds
    storageRedundancy: storageRedundancy

    sqlSkuName: sqlSkuName
    sqlSkuTier: sqlSkuTier

    // Required for KV RBAC assignment inside data.bicep
    uamiComputePrincipalId: identityModule.outputs.uamiComputePrincipalId
  }
  dependsOn: [
    identityModule
    networkingModule
    dnsModule
  ]
}

module computeModule 'modules/compute.bicep' = if (doPhase2) {
  name: 'deploy-compute'
  params: {
    environment: environment
    location: location
    tags: tags
    subnetIds: networkingModule.outputs.subnetIds
    dnsZoneIds: dnsModule.outputs.zoneIds
    uamiComputeId: identityModule.outputs.uamiComputeId
    uamiComputePrincipalId: identityModule.outputs.uamiComputePrincipalId
    uamiApimId: identityModule.outputs.uamiApimId
    webAspSkuName: webAspSkuName
    webAspSkuTier: webAspSkuTier
    funcAspSkuName: funcAspSkuName
    funcAspSkuTier: funcAspSkuTier
  }
  dependsOn: [
    identityModule
    networkingModule
    dnsModule
  ]
}

// ============================================================================
// Phase 3
// ============================================================================
module securityModule 'modules/security.bicep' = if (doPhase3) {
  name: 'deploy-security'
  params: {
    environment: environment
    location: location
    tags: tags
    apimId: computeModule.outputs.apimId
    apimHostname: computeModule.outputs.apimGatewayUrl
    wafMode: wafMode
    enableBotProtection: enableBotProtection
    stripeWebhookAllowedIpCidrs: stripeWebhookAllowedIpCidrs
    enablePrivateLinkToOrigin: enablePrivateLinkToOrigin
    privateLinkLocation: privateLinkLocation
    privateLinkRequestMessage: privateLinkRequestMessage
  }
  dependsOn: [
    computeModule
  ]
}

// ---------------------------------------------------------------------------
// Phase 4: Policy / Monitoring / Defender
// ---------------------------------------------------------------------------

module monitoringModule 'modules/monitoring.bicep' = if (doPhase4) {
  name: 'monitoring-${environment}'
  params: {
    environment: environment
    location: location
    tags: tags
  }
}

module policyModule 'modules/policy.bicep' = if (doPhase4 && enablePolicyAssignments) {
  name: 'policy-${environment}'
  params: {
    environment: environment
    location: location
    tags: tags
  }
}

module defenderModule 'modules/defender.bicep' = if (doPhase4 && enableDefender) {
  name: 'defender-${environment}'
  scope: subscription()
}

// ============================================================================
// Outputs
// ============================================================================
output frontDoorEndpoint string = doPhase3 ? securityModule.outputs.frontDoorEndpoint : ''
output firewallPrivateIp string = doPhase1 ? egressModule.outputs.firewallPrivateIp : ''
output apimGatewayUrl string = doPhase2 ? computeModule.outputs.apimGatewayUrl : ''
output webApp1Hostname string = doPhase2 ? computeModule.outputs.webApp1Hostname : ''
output webApp2Hostname string = doPhase2 ? computeModule.outputs.webApp2Hostname : ''
