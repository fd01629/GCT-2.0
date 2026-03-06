# GCT Infrastructure (Enterprise Bicep)

## Overview
This repository deploys GCT infrastructure using an enterprise pattern:
- **Subscription-scope wrapper** creates/updates the target Resource Group.
- **Resource-group scope** `infra/main.bicep` deploys infrastructure in phases.

## Folder Structure
- `infra/` Bicep entrypoints and environment parameter files
  - `main.sub.bicep` (subscription scope)
  - `main.bicep` (resource group scope)
  - `main.dev.bicepparam`, `main.uat.bicepparam`, `main.prd.bicepparam`
  - `modules/` modular components
- `deploy-all.ps1` local phase-wise runner (subscription scope)
- `pipelines/` Azure DevOps pipeline (optional)

## Deployment Phases
Phase 1:
- Identity (UAMIs)
- Networking (VNet, subnets, NSGs)
- Egress (NAT or Firewall + UDR) + Bastion
- Private DNS zones

Phase 2:
- Data (Storage, Key Vault, App Config, SQL + Private Endpoints)
- Compute (Web Apps, Functions + Function storage PE, APIM internal)

Phase 3:
- Edge (Front Door Premium + WAF + optional Private Link to APIM origin)

## Local Deployment (recommended for DEV/UAT/PRD tests)
### Validate only
```powershell
cd gct-infra
.\deploy-all.ps1 -Environment dev -Location eastus2
```

### Deploy
```powershell
cd gct-infra
.\deploy-all.ps1 -Environment dev -Location eastus2 -Deploy
```

## Important Enterprise Notes
- Replace placeholder values in `main.*.bicepparam`:
  - `sqlAdminPassword`
  - `sqlAadAdminObjectId`
- If Phase 3 uses Front Door Private Link to APIM, the private link request must be **approved** on the APIM side.
- Resource names that must be globally unique (e.g., Key Vault, Storage) use `uniqueString(...)` patterns where applicable.
