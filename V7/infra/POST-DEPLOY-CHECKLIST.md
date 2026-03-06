# GCT Infrastructure — Post-Deployment & Client Pre-Deployment Guide

---

## Part 1: Post-Deployment Manual Steps (After Every Deploy)

These steps cannot be automated via Bicep and must be done manually.

---

### 1. Wait for APIM to Provision

APIM Developer SKU (dev) and Premium SKU (prod) take **30–45 minutes** to fully activate after deployment.

Check status:
```powershell
az apim show --name <apim-name> --resource-group <rg-name> --query provisioningState
```

Expected: `Succeeded`

---

### 2. Key Vault — Populate Secrets

Bicep creates the Key Vault but does not add secrets. Add the following manually via Portal or CLI:

| Secret Name | Value |
|---|---|
| `sql-connection-string` | Full ADO.NET connection string to SQL DB |
| `storage-connection-string` | Primary connection string for main storage account |
| `stripe-api-key` | Stripe secret key |
| `fedex-api-key` | FedEx API credentials |
| `usps-api-key` | USPS Shipping API credentials |
| Any other 3rd-party secrets | As required |

```powershell
az keyvault secret set --vault-name <kv-name> --name "sql-connection-string" --value "<value>"
```

---

### 3. App Settings — Verify Key Vault References

Web Apps and Function Apps reference KV secrets via managed identity. Verify they resolve:

- Azure Portal → App Service → **Configuration**
- Any setting with a KV reference should show a green checkmark
- Red = managed identity RBAC not applied or secret name mismatch

---

### 4. SQL Server — Set AAD Admin (if skipped)

In dev, `sqlAadAdminObjectId` is left empty, so AAD admin setup is skipped.
Set it after deploy if needed:

```powershell
az sql server ad-admin create `
  --resource-group <rg-name> `
  --server <sql-server-name> `
  --display-name "GCT-SQL-Admins" `
  --object-id <aad-group-object-id>
```

---

### 5. APIM — Configure APIs

After APIM provisions:
- Import API definitions (OpenAPI / WSDL)
- Set backend URLs pointing to Web Apps and Function Apps
- Configure products, subscriptions, and rate limits
- Set named values (referencing KV secrets where applicable)

---

### 6. Front Door — Update Origin (Phase 3 Skipped in Dev)

Since `enablePhase3 = false` in dev, the existing AFD must be updated to point to the new APIM gateway URL.

Get the new APIM URL:
```powershell
az deployment sub show `
  --name <deployment-name> `
  --query properties.outputs.apimGatewayUrl.value `
  -o tsv
```

Then update the AFD origin host in the Portal or via CLI.

---

### 7. Action Group Emails — Verify Mailboxes Exist

The monitoring module uses these hardcoded addresses:
- `gct-dev-alerts@fulcrumdigital.com` (order processing alerts)
- `gct-security-alerts@fulcrumdigital.com` (security alerts)

Verify these mailboxes exist. If not, update `modules/monitoring.bicep` before deploying to client.

---

### 8. Private DNS Resolution — Smoke Test

From a VM inside the VNet (connect via Azure Bastion), verify private endpoint DNS resolves correctly:

```bash
nslookup <sql-server-name>.database.windows.net
nslookup <keyvault-name>.vault.azure.net
nslookup <storage-name>.blob.core.windows.net
nslookup <storage-name>.queue.core.windows.net
nslookup <storage-name>.file.core.windows.net
```

All should resolve to **private IPs** (10.x.x.x), not public IPs.

---

### 9. WAF Mode — Switch to Prevention Before Go-Live

Current dev setting is `Detection` (logs but does not block).
Change to `Prevention` in the bicepparam before client/prod deploy:

```bicep
param wafMode = 'Prevention'
```

---

### 10. Policy & Defender — Enable When Roles Are Granted

Currently disabled due to insufficient permissions. Once the client grants the required roles:

| Module | Role Required | Param to Enable |
|---|---|---|
| `policy.bicep` | Resource Policy Contributor or Owner | `enablePolicyAssignments = true` |
| `defender.bicep` | Security Admin or Owner (subscription) | `enableDefender = true` |

---

---

## Part 2: Client Environment Pre-Deployment Checklist

Run all quota checks in the **client's subscription and target region** before deploying.

---

### Quota Checks

```powershell
# Set to client subscription
az account set --subscription <client-subscription-id>

# App Service — Standard cores (Web ASP: S1 or P1v3)
az vm list-usage --location <region> --query "[?name.value=='cores']" -o table

# App Service — ElasticPremium cores (Func ASP: EP1 or EP2)
az vm list-usage --location <region> --query "[?contains(name.localizedValue,'Elastic')]" -o table

# Public IP addresses
az network list-usages --location <region> --query "[?name.value=='PublicIPAddresses']" -o table

# Virtual Networks
az network list-usages --location <region> --query "[?name.value=='VirtualNetworks']" -o table

# Confirm APIM Premium SKU available in region
az apim check-name-availability --name test-apim-check-001 --location <region>
```

---

### Minimum Quota Requirements

| Resource | Dev SKU | Prod SKU | Min Quota Needed |
|---|---|---|---|
| Web App Service Plan | S1 (1 core) | P1v3 (1 core) | 2+ Standard or PremiumV3 cores |
| Function App Service Plan | EP1 (1 core) | EP2 (2 cores) | 2+ ElasticPremium cores |
| APIM | Developer (1 unit) | Premium (2 units) | Confirm Premium available in region |
| Public IPs | 2 (NAT GW + Bastion) | 3 (+ Firewall if `egressMode=firewall`) | 3+ public IPs |
| Azure Firewall | Not deployed (NAT mode) | Optional | 1 if `egressMode = firewall` |
| Azure Bastion | Standard SKU | Standard SKU | 1 per VNet |
| Private Endpoints | ~11 | ~11 | Default 1000 — no action needed |
| Log Analytics Workspaces | 4 | 4 | Default limit sufficient |
| Application Insights | 12 | 12 | Default limit sufficient |

---

### Client Information to Gather Before Deploy

| Item | Bicep Param | Notes |
|---|---|---|
| Target Azure region | `location` | Confirm APIM Premium available there |
| VNet CIDR (non-overlapping) | `vnetAddressPrefix` | Must not conflict with hub or on-prem |
| Subnet CIDRs | `subnetPrefixes` | All 8 subnets — see layout below |
| Hub VNet resource ID | `hubVnetId` | Leave empty if no hub-spoke |
| DDoS plan exists? | `enableDdosProtection` | Set `true` if client has an existing DDoS plan |
| AAD group Object ID for SQL admin | `sqlAadAdminObjectId` | Required for AAD auth on SQL |
| AAD group display name for SQL admin | `sqlAadAdminName` | e.g. `GCT-SQL-Admins` |
| Stripe webhook source IPs | `stripeWebhookAllowedIpCidrs` | For WAF allowlist rule |
| Egress mode preference | `egressMode` | `nat` (cheaper) or `firewall` (more control) |
| Storage redundancy | `storageRedundancy` | Use `ZRS` or `GZRS` for prod (not `LRS`) |
| SQL SKU for prod | `sqlSkuName` / `sqlSkuTier` | Upgrade from `S0/Standard` for prod workloads |
| WAF mode | `wafMode` | `Prevention` for prod |
| Front Door needed? | `enablePhase3` | Set `true` for prod; `enablePrivateLinkToOrigin = true` |
| Resource Policy Contributor role granted? | `enablePolicyAssignments` | Required to deploy `policy.bicep` |
| Security Admin role granted? | `enableDefender` | Required to deploy `defender.bicep` |

---

### Required Subnet Layout (all 8 must be non-overlapping within VNet)

| Subnet | Purpose | Min Size |
|---|---|---|
| `api` | API integration components | /28 (11 IPs) |
| `apim` | APIM Internal VNet injection | /28 (11 IPs) |
| `web` | Web App VNet integration | /28 (11 IPs) |
| `func` | Function App VNet integration | /28 (11 IPs) |
| `data` | All private endpoints | **/24 (251 IPs) — do not use /28** |
| `keyvault` | Key Vault private endpoint (optional split) | /28 (11 IPs) |
| `firewall` | Azure Firewall (must be named `AzureFirewallSubnet`) | /26 (59 IPs) |
| `bastion` | Azure Bastion (must be named `AzureBastionSubnet`) | /26 (59 IPs) |

> **Important**: The `data` subnet must be at least **/24**. A /28 will be exhausted by the ~11 private endpoints deployed in Phase 2.

---

### Role Assignments Needed on Client Subscription

| Role | Scope | Purpose |
|---|---|---|
| Contributor | Resource Group | Deploy all Phase 1–2 resources |
| Resource Policy Contributor | Resource Group | Deploy Phase 4 policy assignments |
| Security Admin | Subscription | Deploy Phase 4 Defender pricing tiers |

---

*Last updated: 2026-03-05*
