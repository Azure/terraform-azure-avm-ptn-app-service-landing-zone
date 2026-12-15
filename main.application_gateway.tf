module "application_gateway" {
  source  = "Azure/avm-res-network-applicationgateway/azurerm"
  version = "0.6.0"
  count   = var.application_gateway_enabled && length(var.web_apps) > 0 ? 1 : 0

  # Required inputs
  location  = var.location
  name      = coalesce(var.application_gateway_name, module.naming.resource_names.application_gateway)
  parent_id = local.resource_group_id
  # Optional inputs
  autoscale_configuration                = var.application_gateway_autoscale_configuration
  backend_address_pools                  = local.application_gateway_backend_address_pools_v060
  backend_http_settings_collection       = local.application_gateway_backend_http_settings_collection_v060
  diagnostic_settings                    = var.alz_platform_landing_zone_diagnostic_settings_mode_enabled ? {} : local.application_gateway_diagnostic_settings
  enable_http2                           = var.application_gateway_http2_enabled
  enable_telemetry                       = var.enable_telemetry
  frontend_ip_configurations             = local.application_gateway_frontend_ip_configurations_v060
  frontend_ports                         = local.application_gateway_frontend_ports_v060
  gateway_ip_configurations              = local.application_gateway_gateway_ip_configurations_v060
  http_listeners                         = local.application_gateway_http_listeners_v060
  lock                                   = var.application_gateway_lock
  managed_identities                     = local.application_gateway_effective_managed_identities
  probes                                 = local.application_gateway_probes_v060
  public_ip_addresses                    = local.application_gateway_public_ip_addresses_v060
  redirect_configurations                = local.application_gateway_redirect_configurations_v060
  request_routing_rules                  = local.application_gateway_request_routing_rules_v060
  rewrite_rule_sets                      = local.application_gateway_rewrite_rule_sets_v060
  role_assignments                       = var.application_gateway_role_assignments
  sku                                    = local.application_gateway_sku_v060
  ssl_certificates                       = local.application_gateway_effective_ssl_certificates_v060
  ssl_policy                             = var.application_gateway_ssl_policy
  tags                                   = try(coalesce(var.application_gateway_tags, var.tags), {})
  trusted_root_certificates              = local.application_gateway_trusted_root_certificates_v060
  url_path_maps                          = local.application_gateway_url_path_maps_v060
  web_application_firewall_configuration = local.application_gateway_waf_configuration_v060
  zones                                  = tolist(var.application_gateway_zones)
}
