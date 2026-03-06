using './main.sub.bicep'

param environment = 'uat'
param location = 'eastus2'

param resourceGroupName = 'rg-gct-uat-001'


param enablePrivateLinkToOrigin = true
param privateLinkLocation = 'eastus2'
param privateLinkRequestMessage = 'Azure Front Door private connectivity request'
param tags = {
  environment: 'uat'
  project: 'gct'
  owner: 'cloud-team'
  costCenter: 'uat'
}

param enablePhase1 = true
param enablePhase2 = true
param enablePhase3 = true
param enablePhase4 = false

// -----------------------
// Network CIDRs (UAT)
// -----------------------
param vnetAddressPrefix = '10.210.0.0/22'

param subnetPrefixes = {
  api: '10.210.0.0/28'
  apim: '10.210.0.16/27'
  web: '10.210.0.48/28'
  func: '10.210.0.64/28'
  data: '10.210.0.80/27'
  keyvault: '10.210.0.112/28'
  firewall: '10.210.0.192/26'
  bastion: '10.210.1.0/26'
}

param hubVnetId = ''
param enableDdosProtection = true

// Egress (UAT recommended: Firewall)
param egressMode = 'firewall'
param firewallPolicyTier = 'Standard'

param allowedEgressFqdns = [
  'api.stripe.com'
  'api.fedex.com'
  'secure.shippingapis.com'
]

// WAF
param wafMode = 'Prevention'

// Bot protection + Stripe webhook allowlisting
param enableBotProtection = true
param stripeWebhookAllowedIpCidrs = [
  // Add Stripe webhook IPs/CIDRs approved by security
]

// SQL (replace secure values)
param sqlAdminLogin = 'gctadmin'
param sqlAdminPassword = 'REPLACE_WITH_SECURE_VALUE'
param sqlAadAdminObjectId = '00000000-0000-0000-0000-000000000000'
param sqlAadAdminName = 'GCT-SQL-Admins'
param sqlSkuName = 'S1'
param sqlSkuTier = 'Standard'

// Storage
param storageRedundancy = 'ZRS'
