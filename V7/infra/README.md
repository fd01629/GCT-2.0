# GCT Azure Infrastructure — Bicep Deployment

## Architecture Overview

Secured Azure architecture for the GCT e-commerce platform (Lien Release Letters & Duplicate Titles), aligned with the [Azure Well-Architected Framework](https://learn.microsoft.com/azure/well-architected/) and the [Baseline Zone-Redundant Web Application](https://learn.microsoft.com/azure/architecture/web-apps/app-service/architectures/baseline-zone-redundant) reference architecture.

```
                    INTERNET
                       │
                Azure Front Door Premium (WAF + DDoS)
                       │ Private Link
                   Azure APIM (Private Endpoint)
                       │
            ┌──────────┼──────────┐
            │          │          │
        Web Apps   Functions   Logic App
        (VNet Int)  (VNet Int)  
            │          │
            └────┬─────┘
                 │ Private Endpoints
        ┌────────┼────────┐
        │        │        │
    SQL DB   Key Vault  Storage (10)
        │        │        │
        └────────┼────────┘
                 │ UDR → Azure Firewall
                 │ (FQDN: stripe, fedex, usps)
                 ▼
            INTERNET (allowed FQDNs only)
```

## Module Structure

```
infra/
├── main.bicep                  # Orchestrator — wires all modules
├── main.dev.bicepparam         # Dev parameters (P1v3, LRS, WAF Detection, governance/RBAC skipped)
├── main.uat.bicepparam         # UAT parameters (P1v3, ZRS, WAF Prevention)
├── main.prd.bicepparam         # Prod parameters (P1v3, GRS, WAF Prevention, Premium Firewall)
├── Blockers.md                 # Active deployment blockers with resolution steps
├── modules/
│   ├── networking.bicep        # VNet, 10 subnets, 8 NSGs, UDRs, Peering
│   ├── identity.bicep          # 3 User-Assigned Managed Identities
│   ├── dns.bicep               # 9 Private DNS Zones
│   ├── data.bicep              # SQL, 10 Storage, Key Vault, App Config + 13 PEs (ns suffix for global uniqueness)
│   ├── compute.bicep           # APIM, 2 Web Apps, 2 Functions, Logic App + 5 PEs + metric alerts (ns suffix)
│   ├── security.bicep          # Front Door Premium, WAF, Azure Firewall, Bastion
│   ├── monitoring.bicep        # 4 LAW, 12 App Insights, Scheduled Query Alerts, Action Groups
│   ├── policy.bicep            # Azure Policy — 5 assignments at RG scope (Gap #16)
│   └── defender.bicep          # Microsoft Defender for Cloud at subscription scope (Gap #17)
└── README.md
```

## Gap Coverage Matrix

| Gap # | Description | Module | Status |
|-------|-------------|--------|--------|
| 1 | No Azure Front Door | security.bicep | ✅ Front Door Premium + Private Link to APIM |
| 2 | No WAF on any layer | security.bicep | ✅ WAF with OWASP 3.2 + Bot Manager + Stripe IP allowlist |
| 3 | App Gateway is a shell | security.bicep | ✅ Replaced with Front Door → APIM (Dev), App GW removed |
| 4 | No DDoS Protection | networking.bicep | ✅ Parameterized (off for Dev, on for UAT/Prod) |
| 5 | APIM publicly accessible | compute.bicep | ✅ publicNetworkAccess: Disabled + Private Endpoint |
| 6 | App Services public | compute.bicep | ✅ VNet integrated + publicNetworkAccess: Disabled |
| 7 | Function Apps public | compute.bicep | ✅ VNet integrated + publicNetworkAccess: Disabled |
| 8 | No egress control | security.bicep | ✅ Azure Firewall with FQDN rules + UDRs on compute |
| 9 | Storage accounts open | data.bicep | ✅ All 10: publicNetworkAccess: Disabled, defaultAction: Deny |
| 10 | Key Vault publicly accessible | data.bicep | ✅ Private Endpoint + publicNetworkAccess: Disabled |
| 11 | App Config no PE | data.bicep | ✅ Private Endpoint + disableLocalAuth: true |
| 12 | SQL public access | data.bicep | ✅ publicNetworkAccess: Disabled + restrictOutbound |
| 13 | Only 2 of 15 PEs | data.bicep + compute.bicep | ✅ All PaaS services have PEs (13 blob + file + SQL + KV + AppConfig + APIM + 2 WebApps + 2 Functions) |
| 14 | Mixed identity model | identity.bicep | ✅ Standardized on User-Assigned MIs per workload |
| 15 | SQL admin login remnant | data.bicep | ✅ azureADOnlyAuthentication: true |
| 16 | No Azure Policy | policy.bicep | ✅ 5 policy assignments (deny public, require TLS) |
| 17 | No Microsoft Defender | defender.bicep | ✅ Defender for App Service, SQL, Storage, Key Vault (subscription scope) |
| 18 | ASP sprawl (5 plans) | compute.bicep | ✅ Consolidated to 2 plans (web + func) |
| 19 | Parking page apps | compute.bicep | ⚠️ Deploy actual code (application team responsibility) |
| 20 | Stripe webhook ingress | security.bicep | ✅ Front Door WAF custom rule with Stripe IP allowlist |
| 21 | FedEx/USPS API egress | security.bicep | ✅ Firewall FQDN rules for apis.fedex.com, api.usps.com |
| 22 | Stripe API egress | security.bicep | ✅ Firewall FQDN rule for api.stripe.com |

### Network Gaps

| Gap | Description | Module | Status |
|-----|-------------|--------|--------|
| N1 | Cross-region VNet | networking.bicep | ✅ VNet deployed in EUS2 (same as compute) |
| N2 | No AzureFirewallSubnet | networking.bicep | ✅ Added 10.110.232.192/26 |
| N3 | No AzureBastionSubnet | networking.bicep | ✅ Added 10.110.233.0/26 |
| N4 | Subnet sizing (/28) | networking.bicep | ⚠️ Monitored — 14 IPs per subnet |
| N5 | Function subnet lacks delegation | networking.bicep | ✅ Microsoft.Web/serverFarms delegation added |
| N6 | Web subnet lacks delegation | networking.bicep | ✅ Microsoft.Web/serverFarms delegation added |
| N7 | Hub peering blocks forwarded traffic | networking.bicep | ✅ allowForwardedTraffic: true |
| N8 | App Gateway is a shell | security.bicep | ✅ Removed — Front Door replaces it for Dev |
| N9 | Available address space | networking.bicep | ✅ Plenty of room |

## Environment Differences (Section 5.2)

| Aspect | Dev | UAT | Prod |
|--------|-----|-----|------|
| Storage | Standard_LRS | Standard_ZRS | Standard_GRS |
| ASP SKU | P1v3 ¹ | P1v3 | P1v3 (zone-redundant) |
| SQL SKU | GP_S_Gen5_1 | S1 | BC_Gen5_2 (zone-redundant) |
| WAF Mode | Detection | Prevention | Prevention |
| Firewall Tier | Standard | Standard | Premium (TLS inspection) |
| DDoS | Off | On | On |
| KV Purge Protection | Off | Off | On |
| Bastion SKU | Basic | Basic | Standard |

> ¹ Dev uses P1v3 because Standard (S1) and PremiumV2 quota is 0 in the nonprod subscription.
> See [Blockers.md](./Blockers.md) — Blocker #1 for quota increase request steps.

## Deployment

```bash
# Set required environment variable first
$env:SQL_ADMIN_PASSWORD = "<your-secure-password>"

# Dev
az deployment group create \
  --resource-group rg-gct-dev-eus2-001 \
  --template-file main.bicep \
  --parameters main.dev.bicepparam

# UAT
az deployment group create \
  --resource-group rg-gct-uat-eus2-001 \
  --template-file main.bicep \
  --parameters main.uat.bicepparam

# Prod
az deployment group create \
  --resource-group rg-gct-prd-eus2-001 \
  --template-file main.bicep \
  --parameters main.prd.bicepparam
```

### What-if (preview changes without deploying)

```bash
az deployment group what-if \
  --resource-group rg-gct-dev-eus2-001 \
  --template-file main.bicep \
  --parameters main.dev.bicepparam
```

## Pre-requisites

1. **Replace placeholders** in `.bicepparam` files:
   - `sqlAadAdminObjectId` — real Object ID of the `GCT-SQL-Admins` Azure AD group (currently placeholder)
   - `hubVnetId` — Hub VNet resource ID (leave empty to skip peering)
2. **Set environment variable**: `SQL_ADMIN_PASSWORD` (used by bicepparam via `readEnvironmentVariable`)
3. **Resource Group** must exist before deployment
4. **App Service Plan quota** — request P1v3 quota (≥ 2 units) in East US 2 for this subscription before compute module can deploy. See [Blockers.md](./Blockers.md).
5. **Permissions**:
   - Infrastructure: **Contributor** on the resource group
   - RBAC assignments (`deployRoleAssignments=true`): **User Access Administrator** on the RG
   - Governance (`deployGovernance=true`): **Resource Policy Contributor** on subscription + **Security Admin** or **Owner**

### Feature flags

| Parameter | Default | Purpose | Requires |
|-----------|---------|---------|---------|
| `deployGovernance` | `true` | Deploy Policy + Defender modules | Resource Policy Contributor + Security Admin |
| `deployRoleAssignments` | `true` | Deploy RBAC role assignments for MIs | User Access Administrator on RG |

Set both to `false` in dev bicepparam when deploying without elevated permissions.

## Deployment Status (Dev — last attempted: 2026-02-28)

| Module | Status | Notes |
|--------|--------|-------|
| identity | ✅ Deployed | 3 UAMIs |
| networking | ✅ Deployed | VNet, subnets, NSGs, UDRs |
| dns | ✅ Deployed | 9 Private DNS Zones + VNet links |
| monitoring | ✅ Deployed | 4 LAWs, 12 App Insights, alerts |
| data | ✅ Deployed | SQL, 10 storage, KV, App Config, 13 PEs |
| compute | ❌ Blocked | App Service Plan quota = 0 — see Blocker #1 |
| security | ❌ Pending | Depends on compute (APIM ID/hostname) |
| policy | ⚠️ Skipped | `deployGovernance=false` — see Blocker #3 |
| defender | ⚠️ Skipped | `deployGovernance=false` — see Blocker #3 |

See [Blockers.md](./Blockers.md) for resolution steps.

## Post-Deployment Steps

1. **Approve Front Door Private Link** connection to APIM (manual in portal)
2. **Update UDR** with actual Azure Firewall private IP from deployment output
3. **Configure Stripe webhook URL** to point to Front Door endpoint
4. **Deploy application code** to App Services and Function Apps
5. **Validate Stripe signature** in application code (Gap #20 — app-level)
6. **Update Stripe webhook IPs** in WAF custom rule periodically
7. **Enable RBAC role assignments** — set `deployRoleAssignments=true` once permissions granted (Blocker #2)
8. **Enable governance** — set `deployGovernance=true` once permissions granted (Blocker #3)
9. **Set real SQL AAD admin OID** in bicepparam and redeploy (Blocker #4)
