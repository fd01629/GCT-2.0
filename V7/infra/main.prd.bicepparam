using './main.sub.bicep'

param environment = 'prd'
param location = 'eastus2'

param resourceGroupName = 'rg-gct-prd-001'


param enablePrivateLinkToOrigin = true
param privateLinkLocation = 'eastus2'
param privateLinkRequestMessage = 'Azure Front Door private connectivity request'
param tags = {
  environment: 'prd'
  project: 'gct'
  owner: 'cloud-team'
  costCenter: 'prd'
}

param enablePhase1 = true
param enablePhase2 = true
param enablePhase3 = true
param enablePhase4 = false

// -----------------------
// Network CIDRs (PRD)
// -----------------------
param vnetAddressPrefix = '10.220.0.0/22'

param subnetPrefixes = {
  api: '10.220.0.0/28'
  apim: '10.220.0.16/27'
  web: '10.220.0.48/28'
  func: '10.220.0.64/28'
  data: '10.220.0.80/27'
  keyvault: '10.220.0.112/28'
  firewall: '10.220.0.192/26'
  bastion: '10.220.1.0/26'
}

param hubVnetId = ''
param enableDdosProtection = true

// Egress (PRD required: Firewall)
param egressMode = 'firewall'
param firewallPolicyTier = 'Premium'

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
param sqlSkuName = 'P1'
param sqlSkuTier = 'Premium'

// Storage
param storageRedundancy = 'ZRS'
