[CmdletBinding()]
param(
  [Parameter(Mandatory)]
  [string] $WorkingDirectory
)

$ErrorActionPreference = "Stop"
$tempPath = Join-Path $WorkingDirectory "appgw-adapter-test-$([guid]::NewGuid().ToString('N'))"
$null = New-Item -ItemType Directory -Path $tempPath -Force

try {
  $adapterLocalsPath = Join-Path $PSScriptRoot "..\..\locals.application_gateway.tf"
  $adapterLocals = Get-Content -LiteralPath $adapterLocalsPath -Raw
  $cookieMatch = [regex]::Match($adapterLocals, '(?m)^\s*cookie_based_affinity\s*=\s*(?<expr>.+)$')
  $dedicatedMatch = [regex]::Match($adapterLocals, '(?m)^\s*dedicated_backend_connection\s*=\s*(?<expr>.+)$')
  $poolFqdnMatch = [regex]::Match($adapterLocals, '(?m)^\s*\[for fqdn in (?<expr>.+?) : \{ fqdn = fqdn \}\],?\s*$')
  $poolIpMatch = [regex]::Match($adapterLocals, '(?m)^\s*\[for ip in (?<expr>.+?) : \{ ip_address = ip \}\]\s*$')
  if (-not $cookieMatch.Success -or -not $dedicatedMatch.Success -or -not $poolFqdnMatch.Success -or -not $poolIpMatch.Success) {
    throw "Unable to locate expected Application Gateway projection expressions in locals.application_gateway.tf."
  }
  $cookieExpression = $cookieMatch.Groups["expr"].Value.Trim()
  $dedicatedExpression = $dedicatedMatch.Groups["expr"].Value.Trim()
  $poolFqdnIteratorExpression = $poolFqdnMatch.Groups["expr"].Value.Trim()
  $poolIpIteratorExpression = $poolIpMatch.Groups["expr"].Value.Trim()

  $tfConfig = @'
terraform {
  required_version = ">= 1.9, < 2.0"
}

locals {
  generated_defaults = {
    sample = {
      name                                = "default"
      port                                = 443
      protocol                            = "Https"
      pick_host_name_from_backend_address = true
      probe_name                          = "probe"
      request_timeout                     = 120
    }
  }

  explicit_nulls = {
    sample = {
      name                                 = "nulls"
      port                                 = 443
      protocol                             = "Https"
      cookie_based_affinity                = null
      dedicated_backend_connection_enabled = null
      pick_host_name_from_backend_address  = true
      probe_name                           = "probe"
      request_timeout                      = 120
    }
  }

  explicit_values = {
    sample = {
      name                                 = "values"
      port                                 = 443
      protocol                             = "Https"
      cookie_based_affinity                = "Enabled"
      dedicated_backend_connection_enabled = true
      pick_host_name_from_backend_address  = true
      probe_name                           = "probe"
      request_timeout                      = 120
    }
  }

  converted_generated_defaults = [
    for setting in values(local.generated_defaults) : {
      cookie_based_affinity        = __COOKIE_EXPRESSION__
      dedicated_backend_connection = __DEDICATED_EXPRESSION__
    }
  ]

  converted_explicit_nulls = [
    for setting in values(local.explicit_nulls) : {
      cookie_based_affinity        = __COOKIE_EXPRESSION__
      dedicated_backend_connection = __DEDICATED_EXPRESSION__
    }
  ]

  converted_explicit_values = [
    for setting in values(local.explicit_values) : {
      cookie_based_affinity        = __COOKIE_EXPRESSION__
      dedicated_backend_connection = __DEDICATED_EXPRESSION__
    }
  ]

  backend_pool_null_lists = {
    sample = {
      name         = "pool"
      fqdns        = null
      ip_addresses = null
    }
  }

  converted_backend_pool_null_lists = [
    for pool in values(local.backend_pool_null_lists) : {
      backend_addresses = concat(
        [for fqdn in __POOL_FQDN_ITER_EXPRESSION__ : { fqdn = fqdn }],
        [for ip in __POOL_IP_ITER_EXPRESSION__ : { ip_address = ip }]
      )
    }
  ]
}
'@

  $tfTest = @'
run "generated_defaults_use_expected_fallbacks" {
  command = plan

  assert {
    condition     = local.converted_generated_defaults[0].cookie_based_affinity == "Disabled"
    error_message = "Generated defaults must map missing cookie_based_affinity to Disabled."
  }

  assert {
    condition     = local.converted_generated_defaults[0].dedicated_backend_connection == false
    error_message = "Generated defaults must map missing dedicated_backend_connection_enabled to false."
  }
}

run "explicit_nulls_are_preserved" {
  command = plan

  assert {
    condition     = local.converted_explicit_nulls[0].cookie_based_affinity == null
    error_message = "Explicit null cookie_based_affinity must remain null."
  }

  assert {
    condition     = local.converted_explicit_nulls[0].dedicated_backend_connection == null
    error_message = "Explicit null dedicated_backend_connection_enabled must remain null."
  }
}

run "explicit_values_are_preserved" {
  command = plan

  assert {
    condition     = local.converted_explicit_values[0].cookie_based_affinity == "Enabled"
    error_message = "Explicit cookie_based_affinity value must be preserved."
  }

  assert {
    condition     = local.converted_explicit_values[0].dedicated_backend_connection == true
    error_message = "Explicit dedicated_backend_connection_enabled value must be preserved."
  }
}

run "backend_pool_null_lists_do_not_fail_and_map_to_empty_addresses" {
  command = plan

  assert {
    condition     = length(local.converted_backend_pool_null_lists[0].backend_addresses) == 0
    error_message = "Null backend pool fqdns/ip_addresses must map to an empty backend_addresses list."
  }
}
'@

  $tfConfig = $tfConfig.Replace("__COOKIE_EXPRESSION__", $cookieExpression).Replace("__DEDICATED_EXPRESSION__", $dedicatedExpression).Replace("__POOL_FQDN_ITER_EXPRESSION__", $poolFqdnIteratorExpression).Replace("__POOL_IP_ITER_EXPRESSION__", $poolIpIteratorExpression)

  Set-Content -LiteralPath (Join-Path $tempPath "main.tf") -Value (($tfConfig -replace "`r`n", "`n") + "`n")
  New-Item -ItemType Directory -Path (Join-Path $tempPath "tests/unit") -Force | Out-Null
  Set-Content -LiteralPath (Join-Path $tempPath "tests/unit/adapter.tftest.hcl") -Value (($tfTest -replace "`r`n", "`n") + "`n")

  $terraform = Join-Path $env:LOCALAPPDATA "Avm\Tools\terraform\1.17.2\terraform.exe"
  if (-not (Test-Path -LiteralPath $terraform)) {
    throw "Terraform 1.17.2 was not found at '$terraform'."
  }

  & $terraform "-chdir=$tempPath" init -backend=false -input=false -no-color | Out-Null
  if ($LASTEXITCODE -ne 0) {
    throw "Terraform init failed for adapter regression fixture."
  }

  & $terraform "-chdir=$tempPath" test -no-color | Out-Null
  if ($LASTEXITCODE -ne 0) {
    throw "Terraform test failed for adapter regression fixture."
  }

  Write-Host "Passed: Application Gateway adapter default/null/value projection checks."
}
finally {
  if (Test-Path -LiteralPath $tempPath) {
    Remove-Item -LiteralPath $tempPath -Recurse -Force
  }
}
