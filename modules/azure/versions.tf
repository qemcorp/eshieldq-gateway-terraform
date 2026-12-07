terraform {
  required_version = ">= 1.9"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    # only used by the opt-in dev SSH-key path (var.generate_ssh_key)
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
  }
}
