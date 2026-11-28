output "vm_public_ip" {
  value = module.vm.public_ip
}

output "api_health_url" {
  value = module.vm.health_url
}
