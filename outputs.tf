output "resource_group_name" {
  value = azurerm_resource_group.main.name
}

output "storage_account_name" {
  value = azurerm_storage_account.main.name
}

output "virtual_network_name" {
  value = azurerm_virtual_network.main.name
}

output "app_subnet_id" {
  value = azurerm_subnet.app.id
}

output "vm_public_ip" {
  value = azurerm_public_ip.vm.ip_address
}

output "api_health_url" {
  value = "http://${azurerm_public_ip.vm.ip_address}:8000/health"
}