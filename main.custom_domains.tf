resource "azapi_resource" "custom_domains" {
  for_each = var.custom_domains

  name      = (each.value.validation_type == "cname-delegation" && each.value.cname_name != null && each.value.cname_name != "" && each.value.cname_zone_name != null && each.value.cname_zone_name != "") ? coalesce(each.value.domain_name, "${each.value.cname_name}.${each.value.cname_zone_name}") : each.value.domain_name
  parent_id = azapi_resource.this.id
  type      = var.resource_types.web_static_sites_custom_domains
  body = {
    properties = {
      validationMethod = each.value.validation_type
    }
  }
  ignore_body_changes    = length(var.ignore_body_changes.web_static_sites_custom_domains) > 0 ? var.ignore_body_changes.web_static_sites_custom_domains : null
  response_export_values = []
  retry                  = var.retry

  dynamic "timeouts" {
    for_each = var.timeouts == null ? [] : [var.timeouts]

    content {
      create = timeouts.value.create
      delete = timeouts.value.delete
      read   = timeouts.value.read
      update = timeouts.value.update
    }
  }

  depends_on = [
    azapi_resource.dns_cname_records,
    azapi_resource.dns_txt_records
  ]
}

moved {
  from = azurerm_static_web_app_custom_domain.this
  to   = azapi_resource.custom_domains
}

resource "azapi_resource" "dns_cname_records" {
  for_each = { for key, domain in var.custom_domains : key => domain if domain.create_cname_records }

  name      = each.value.cname_name
  parent_id = "${local.dns_zone_resource_group_ids[each.key]}/providers/Microsoft.Network/dnsZones/${each.value.cname_zone_name}"
  type      = var.resource_types.network_dns_zones_cname
  body = {
    properties = merge(
      {
        TTL = each.value.ttl
        # Azure stores the tags the AzureRM provider sent as the record's metadata.
        metadata = coalesce(var.tags, {})
      },
      each.value.cname_target_resource_id == null ? {
        CNAMERecord = { cname = coalesce(each.value.cname_record, azapi_resource.this.output.properties.defaultHostname) }
      } : {},
      each.value.cname_target_resource_id == null ? {} : {
        targetResource = { id = each.value.cname_target_resource_id }
      },
    )
  }
  ignore_body_changes    = length(var.ignore_body_changes.network_dns_zones_cname) > 0 ? var.ignore_body_changes.network_dns_zones_cname : null
  response_export_values = []
  retry                  = var.retry

  dynamic "timeouts" {
    for_each = var.timeouts == null ? [] : [var.timeouts]

    content {
      create = timeouts.value.create
      delete = timeouts.value.delete
      read   = timeouts.value.read
      update = timeouts.value.update
    }
  }
}

moved {
  from = azurerm_dns_cname_record.this
  to   = azapi_resource.dns_cname_records
}

resource "azapi_resource" "dns_txt_records" {
  for_each = { for key, domain in var.custom_domains : key => domain if domain.create_txt_records }

  name      = each.value.txt_name
  parent_id = "${local.dns_zone_resource_group_ids[each.key]}/providers/Microsoft.Network/dnsZones/${each.value.txt_zone_name}"
  type      = var.resource_types.network_dns_zones_txt
  body = {
    properties = {
      TTL = each.value.ttl
      # Azure DNS stores a value in strings of at most 255 characters, and the AzureRM provider split
      # longer values at 254.
      TXTRecords = [
        for record in values(coalesce(each.value.txt_records, {})) : {
          value = [for index in range(0, max(length(record.value), 1), 254) : substr(record.value, index, 254)]
        }
      ]
      metadata = coalesce(var.tags, {})
    }
  }
  ignore_body_changes    = length(var.ignore_body_changes.network_dns_zones_txt) > 0 ? var.ignore_body_changes.network_dns_zones_txt : null
  response_export_values = []
  retry                  = var.retry

  dynamic "timeouts" {
    for_each = var.timeouts == null ? [] : [var.timeouts]

    content {
      create = timeouts.value.create
      delete = timeouts.value.delete
      read   = timeouts.value.read
      update = timeouts.value.update
    }
  }
}

moved {
  from = azurerm_dns_txt_record.this
  to   = azapi_resource.dns_txt_records
}
