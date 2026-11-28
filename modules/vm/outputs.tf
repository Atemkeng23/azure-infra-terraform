output "public_ip" {
  value = azurerm_public_ip.vm.ip_address
}

output "health_url" {
  value = "http://${azurerm_public_ip.vm.ip_address}:8000/health"
}
