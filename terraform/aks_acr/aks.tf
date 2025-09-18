terraform {
  required_version = ">= 1.3.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.113"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "azurerm" {
  features {
    resource_group {
      prevent_deletion_if_contains_resources = false
    }
  }
}

# Random suffix for uniqueness
resource "random_string" "rand" {
  length  = 6
  upper   = false
  special = false
}

# Resource Group
resource "azurerm_resource_group" "rg" {
  name     = "rg-aks-${random_string.rand.result}"
  location = "eastus"
}

# Log Analytics
resource "azurerm_log_analytics_workspace" "log" {
  name                = "log-${random_string.rand.result}"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  sku                 = "PerGB2018"
  retention_in_days   = 30
}

# ACR (Azure Container Registry)
resource "azurerm_container_registry" "acr" {
  name                = "acr${random_string.rand.result}"
  resource_group_name = azurerm_resource_group.rg.name
  location            = azurerm_resource_group.rg.location
  sku                 = "Basic"
  admin_enabled       = true
}

# AKS Cluster
resource "azurerm_kubernetes_cluster" "aks" {
  name                = "demoaks-${random_string.rand.result}"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  dns_prefix          = "dns-${random_string.rand.result}"

  default_node_pool {
    name       = "default"
    node_count = 2
    vm_size    = "Standard_B2ms"
  }

  identity {
    type = "SystemAssigned"
  }

  linux_profile {
    admin_username = "azureuser"

    ssh_key {
      key_data = file("~/.ssh/id_rsa.pub") # Ensure this file exists
    }
  }

  oms_agent {
    log_analytics_workspace_id = azurerm_log_analytics_workspace.log.id
  }

  tags = {
    environment = "demo"
  }
}

# Give AKS permission to pull images from ACR
resource "azurerm_role_assignment" "aks_acr_pull" {
  principal_id         = azurerm_kubernetes_cluster.aks.kubelet_identity[0].object_id
  role_definition_name = "AcrPull"
  scope                = azurerm_container_registry.acr.id
}

# Automatically login & push a sample image to ACR
resource "null_resource" "acr_push" {
  provisioner "local-exec" {
    command = <<EOT
      echo "Logging into ACR and pushing sample image..."
      az acr login --name ${azurerm_container_registry.acr.name}
      docker pull nginx:latest
      docker tag nginx:latest ${azurerm_container_registry.acr.login_server}/nginx:latest
      docker push ${azurerm_container_registry.acr.login_server}/nginx:latest
    EOT
  }

  depends_on = [azurerm_container_registry.acr]
}

# Outputs
output "aks_name" {
  value = azurerm_kubernetes_cluster.aks.name
}

output "acr_login_server" {
  value = azurerm_container_registry.acr.login_server
}

output "kube_config" {
  value     = azurerm_kubernetes_cluster.aks.kube_config_raw
  sensitive = true
}

