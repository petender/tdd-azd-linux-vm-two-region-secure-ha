[comment]: <> (please keep all comment items at the top of the markdown file)
[comment]: <> (please do not change the ***, as well as <div> placeholders for Note and Tip layout)
[comment]: <> (please keep the ### 1. and 2. titles as is for consistency across all demoguides)
[comment]: <> (section 1 provides a bullet list of resources and key resource details)
[comment]: <> (section 2 provides summarized step-by-step instructions on what to demo)

[comment]: <> (this is the section for the Note: item; please do not make any changes here)

---

### Linux VM Two-Region Secure HA - demo scenario

<div style="background: lightgreen;
            font-size: 14px;
            color: black;
            padding: 5px;
            border: 1px solid lightgray;
            margin: 5px;">

**Note:** Below demo steps should be used **as a guideline** for doing your own demos. Please consider contributing to
add additional demo steps.

</div>

[comment]: <> (this is the section for the Tip: item; consider adding a Tip)
[comment]: <> (remove the section between <div> and </div> if there is no tip)

---

### 1. What Resources are getting deployed

This scenario deploys private Linux VM scale sets across `eastus2` and `westus3`. Each regional workload uses
availability zones, an internal load balancer, Azure Firewall, NSGs, and forced-tunnel routes. Traffic Manager provides
health-based global routing. Azure Monitor, Log Analytics, managed identities, and narrow RBAC assignments provide the
operational and least-privilege baseline.

- `rg-%azdenvironmentname%` - Azure resource group for the complete scenario.
- `vnet-lvm2ha-eus2-*` and `vnet-lvm2ha-wus3-*` - Regional virtual networks and isolated subnets.
- `afw-lvm2ha-eus2-*` and `afw-lvm2ha-wus3-*` - Regional Azure Firewalls and policies.
- `lbi-lvm2ha-eus2-*` and `lbi-lvm2ha-wus3-*` - Private regional load balancers.
- `vmss-lvm2ha-eus2-*` and `vmss-lvm2ha-wus3-*` - Zonal Ubuntu VM scale sets without public IP addresses.
- `bas-lvm2ha-*` - Azure Bastion for private SSH administration.
- `tm-lvm2ha-*` - Traffic Manager profile with regional firewall endpoints and health probes.
- `log-lvm2ha-*`, `dcr-lvm2ha-*`, alerts, and workbook - Central monitoring resources.

<br></br>

### 2. What can I demo from this scenario after deployment

1. Open the resource group and group the resources by region and resource type.
1. Show that workload VM scale set instances have private addresses and no public IP addresses.
1. Open each VM scale set and show how instances are distributed across availability zones.
1. Open the workload NSG and show the deny-by-default inbound posture, limited HTTP path, and Bastion-only SSH rule.
1. Open each route table and show the default route to the regional Azure Firewall private IP address.
1. Open each Firewall Policy and show HTTP DNAT to the internal load balancer and restricted workload egress rules.
1. Open the internal load balancers and review their backend pools and `/healthz` probes.
1. Open Traffic Manager and confirm both regional endpoints report `Online`.
1. Browse to the Traffic Manager DNS name and note the region shown by the cloud-init page.
1. Refresh or query DNS from multiple locations to explain performance-based active-active routing.
1. Scale the currently serving regional VM scale set to zero instances to simulate a regional workload failure.
1. Wait for the Traffic Manager endpoint to report `Degraded`, then browse again and confirm the other region responds.
1. Restore the original instance count and confirm both Traffic Manager endpoints return to `Online`.
1. Open the Log Analytics workspace and query VM heartbeat data across both regions.

   ```kusto
   Heartbeat
   | summarize LastHeartbeat=max(TimeGenerated) by Computer, _ResourceId
   | order by LastHeartbeat desc
   ```

1. Open the Azure Monitor workbook and review regional availability, VM health, and firewall activity.
1. Open the VM scale set identity and RBAC assignments to show that runtime access uses managed identity and narrow
   built-in roles rather than credentials or broad Owner and Contributor grants.
1. Connect through Azure Bastion with the configured SSH key to demonstrate private administration without public SSH.

> [!WARNING]
> The current environment was only partially deployed. Complete `azd up` and verify both `/healthz` endpoints before
> presenting the live failover portion of this guide.

[comment]: <> (this is the closing section of the demo steps)
[comment]: <> (please do not change it, to keep the layout consistant with the other demoguides)
<br></br>

---

<div style="background: lightgray;
            font-size: 14px;
            color: black;
            padding: 5px;
            border: 1px solid lightgray;
            margin: 5px;">

**Note:** This is the end of the current demo guide instructions.

</div>
