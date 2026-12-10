terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }
}

provider "azurerm" {
  features {}

  resource_provider_registrations = "none"
}

variable "image_tag" {
  type    = string
  default = "v1"
}

resource "azurerm_resource_group" "blackjack" {
  name     = "rg-midnight-blackjack"
  location = "Central US"
}

resource "azurerm_container_registry" "blackjack" {
  name                = "midnightblackjackf3509a55"
  resource_group_name = azurerm_resource_group.blackjack.name
  location            = "West US 2"
  sku                 = "Basic"
  admin_enabled       = false
}

# Identity the app uses to pull its image (no registry password needed)
resource "azurerm_user_assigned_identity" "blackjack" {
  name                = "id-midnight-blackjack"
  resource_group_name = azurerm_resource_group.blackjack.name
  location            = azurerm_container_registry.blackjack.location
}

resource "azurerm_role_assignment" "acr_pull" {
  scope                = azurerm_container_registry.blackjack.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_user_assigned_identity.blackjack.principal_id
}

resource "azurerm_container_app_environment" "blackjack" {
  name                = "cae-midnight-blackjack"
  resource_group_name = azurerm_resource_group.blackjack.name
  location            = azurerm_container_registry.blackjack.location
}

resource "azurerm_container_app" "blackjack" {
  name                         = "midnight-blackjack"
  resource_group_name          = azurerm_resource_group.blackjack.name
  container_app_environment_id = azurerm_container_app_environment.blackjack.id
  revision_mode                = "Single"

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.blackjack.id]
  }

  registry {
    server   = azurerm_container_registry.blackjack.login_server
    identity = azurerm_user_assigned_identity.blackjack.id
  }

  ingress {
    external_enabled = true
    target_port      = 8501
    transport        = "auto"

    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  template {
    min_replicas = 0 # scales to zero when idle to save money
    max_replicas = 1 # Streamlit keeps game state in memory

    container {
      name   = "blackjack"
      image  = "${azurerm_container_registry.blackjack.login_server}/blackjack:${var.image_tag}"
      cpu    = 0.5
      memory = "1Gi"
    }
  }

  depends_on = [azurerm_role_assignment.acr_pull]
}

output "app_url" {
  value = "https://${azurerm_container_app.blackjack.ingress[0].fqdn}"
}