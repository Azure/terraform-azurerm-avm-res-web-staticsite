# terraform-azurerm-avm-res-web-staticsite

Module to deploy Static Web Apps in Azure.

Private endpoints default to the `staticSites` subresource and IP configuration member. Endpoint-specific locks override inherited locks; omitting an endpoint lock inherits the parent lock when either lock-inheritance option is enabled. Role assignment names and descriptions, lock notes, and IP configuration member names are honored in both DNS-management modes. `resource_private_endpoints` includes endpoints with externally managed DNS zone groups.

 > Note: After the Static Site is provisioned, you'll need to associate your target repository, which contains your web app, to the Static Site, by following the Azure Static Site document. This includes manually configuring the respective YAML file for the GitHub Actions workflow to run.

## Upgrading from a version that used the AzureRM provider

Versions up to 0.7.x managed the resources with the AzureRM provider. This version uses AzAPI for all of
them and includes `moved` blocks, so the static web app, custom domains, DNS records, role assignments,
locks and private endpoints move to their AzAPI addresses without being recreated.

1. Replace `resource_group_name` with `parent_id`, the resource ID of the resource group:

   ```hcl
   parent_id = "/subscriptions/<subscription-id>/resourceGroups/<resource-group-name>"
   ```

1. If the module manages private DNS zone groups, add the `import` block described below.
1. Run `terraform init -upgrade`, then `terraform plan`. Expect in-place updates. Do not apply a plan that
   destroys or replaces any of the resources being migrated.

When `repository_url` is not set, the plan can show `branch`, `provider` and `repositoryUrl` changing to
placeholder values, for example `"main" -> ""`. AzAPI shows the configured body, but these paths are in
`ignore_body_changes`: during the apply it reads the live values and sends those, so the repository stays
connected.

These cases need extra steps:

- **Private DNS zone groups managed by the module** (`private_endpoints_manage_dns_zone_group` is true, the
  default, and a private endpoint sets `private_dns_zone_resource_ids`). The AzureRM provider kept the zone
  group inside the private endpoint, so there is no address to move. Import each one once, or the apply
  stops with `Resource already exists`:

  ```hcl
  import {
    to = module.<module-name>.azapi_resource.private_dns_zone_groups["<key>"]
    id = "/subscriptions/<subscription-id>/resourceGroups/<resource-group-name>/providers/Microsoft.Network/privateEndpoints/<private-endpoint-name>/privateDnsZoneGroups/<zone-group-name>?api-version=2025-05-01"
  }
  ```

- **`ReadOnly` lock.** The upgrade updates the resources in place, which a `ReadOnly` lock blocks. Remove the
  lock with the old version first, then upgrade and restore it.

- **Cross-tenant role assignments** (those that set `delegated_managed_identity_resource_id`). The AzureRM
  provider stored their ID with a `|<tenant-id>` suffix that the `moved` block cannot convert. Remove each
  one from the state and import it at its new address.

Other differences from the AzureRM version:

- App settings are sent to Azure when they change in the configuration. Changes made outside Terraform are not
  detected, because Azure returns app settings only through a separate action that AzAPI cannot use for this.
- The basic authentication password is no longer stored in the state. AzAPI keeps a SHA-256 hash of the request values to notice changes.
- A custom domain with `dns-txt-token` validation: AzAPI waits until Azure has validated the domain, while the
  AzureRM provider stopped when the validation token was available. Add the TXT record while the apply is
  running. The token is shown on the static web app's custom domains page in the Azure portal.
- Set `api_key_output_enabled = false` to keep the deployment token out of the state.
- The `resource` and `resource_private_endpoints` outputs return the attributes listed in their descriptions
  instead of the entire AzureRM resources.
