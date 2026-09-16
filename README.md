<!-- markdownlint-disable MD013 MD033 MD041 -->

<div>

# Linux VM Two-Region Secure HA

Deploy an active-active Linux workload across `eastus2` and `westus3`. Traffic Manager performs global health routing,
Azure Firewall secures each regional edge, and private zonal VM scale sets serve a minimal cloud-init region page.

This template scenario is part of the
[Microsoft Trainer Demo Deploy Catalog](https://aka.ms/trainer-demo-deploy).

</div>

## ⬇️ Installation

Install [Azure Developer CLI](https://learn.microsoft.com/azure/developer/azure-developer-cli/install-azd). You also
need an Azure subscription, an SSH public key, and permission to create resources and role assignments in a resource
group. The scenario does not assign Owner or Contributor roles.

## 🚀 Deploying the scenario in 4 steps

1. Open the scenario folder.

   ```powershell
   Set-Location tdd-azd-linux-vm-two-region-secure-ha
   ```

1. Create an azd environment.

   ```powershell
   azd env new lvm2ha-demo
   ```

1. Configure the SSH key and optional region overrides.

   ```powershell
   azd env set AZURE_SSH_PUBLIC_KEY (Get-Content "$HOME/.ssh/id_rsa.pub" -Raw).Trim()
   azd env set AZURE_LOCATION eastus2
   azd env set AZURE_SECONDARY_LOCATION westus3
   ```

1. Preview and deploy.

   ```powershell
   azd provision --preview
   azd up
   ```

Remove the scenario after the demo to stop charges:

```powershell
azd down --force --purge
```

## What is the demo scenario about?

The scenario demonstrates defense in depth and availability for a small IaaS workload. Weighted Traffic Manager DNS
answers direct clients to healthy regional Azure Firewall public IPs. Firewall DNAT sends HTTP to internal Standard
Load Balancers, which distribute requests across private Trusted Launch Linux VMSS instances in availability zones.
Azure Bastion provides private SSH administration. Azure Monitor Agent, a DCR, Log Analytics, diagnostics, a workbook,
and alerts centralize operations without application credentials.

## 📋 Project Summary

| Property | Value |
| --- | --- |
| Created | 2026-09-16 |
| Last updated | 2026-09-16 |
| Regions | `eastus2`, `westus3` |
| Deployment | Azure Developer CLI and Bicep |
| Industry | General |
| Sample application | None; cloud-init health and region page only |

## Deployment Validation Status

The initial deployment was partial and did not create the load balancers, VM scale sets, Bastion host, or Traffic
Manager profile. The Bicep input issues found during that attempt were corrected; `az bicep build` and
`azd provision --preview --no-prompt` now pass. A complete corrected deployment and live endpoint validation have not
yet been completed.

## 🏛️ Architecture

Traffic Manager provides DNS-based health routing across two regional stamps. Each stamp uses Azure Firewall DNAT,
an internal Standard Load Balancer, and private zonal VM scale set instances. Azure Bastion provides private
administration, while Log Analytics, Azure Monitor Agent, diagnostics, alerts, and a workbook centralize operations.

## Feedback and Contributing

Use the repository contribution process to report issues or propose improvements. Do not publish private keys,
subscription identifiers, or deployment logs containing sensitive values.
