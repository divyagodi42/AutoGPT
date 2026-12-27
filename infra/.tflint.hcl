plugin "azurerm" {
  enabled = true
  version = "0.33.0"
  source  = "github.com/terraform-linters/tflint-ruleset-azurerm"
}

# The deploy plan explicitly blocks data loss unless confirmed, including disk, vault,
# backup and registry deletion; deliberate removal requires the separate destroy workflow.
rule "azurerm_resources_missing_prevent_destroy" {
  enabled = false
}
