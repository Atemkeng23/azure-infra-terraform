variable "project" {
  type    = string
  default = "taskapi"
}

variable "environment" {
  type    = string
  default = "prod"
}

variable "location" {
  type    = string
  default = "swedencentral"
}

variable "address_space" {
  type    = string
  default = "10.20.0.0/16"
}

variable "app_subnet_cidr" {
  type    = string
  default = "10.20.1.0/24"
}

variable "data_subnet_cidr" {
  type    = string
  default = "10.20.2.0/24"
}

variable "vm_size" {
  type    = string
  default = "Standard_B2ats_v2"
}

variable "api_image" {
  type    = string
  default = "ghcr.io/atemkeng23/task-api:b797a29"
}

variable "ssh_public_key_path" {
  type    = string
  default = "~/.ssh/id_azure_dev.pub"
}

variable "admin_cidr" {
  description = "Your public IPv4 as a /32, set with TF_VAR_admin_cidr"
  type        = string
}
