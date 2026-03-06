// ============================================================================
// MODULE: identity.bicep
// Creates standard User Assigned Managed Identities (UAMI)
// ============================================================================

targetScope = 'resourceGroup'

@description('Environment identifier')
@allowed(['dev', 'uat', 'prd'])
param environment string

@description('Primary location')
param location string

@description('Tags')
param tags object

resource uamiCompute 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: 'uami-gct-compute-${environment}-001'
  location: location
  tags: tags
}

resource uamiApim 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: 'uami-gct-apim-${environment}-001'
  location: location
  tags: tags
}

output uamiComputeId string = uamiCompute.id
output uamiComputePrincipalId string = uamiCompute.properties.principalId

output uamiApimId string = uamiApim.id
output uamiApimPrincipalId string = uamiApim.properties.principalId
