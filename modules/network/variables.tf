variable "name_prefix" {
  type = string
}

variable "location" {
  type = string
}

variable "resource_group_name" {
  type = string
}

variable "tags" {
  type    = map(string)
  default = {}
}

variable "address_space" {
  type = string
}

variable "app_subnet_cidr" {
  type = string
}

variable "data_subnet_cidr" {
  type = string
}

variable "admin_cidr" {
  description = "IPv4 CIDR allowed to reach the VM, for example 203.0.113.10/32"
  type        = string

  validation {
    condition     = can(regex("^[0-9]{1,3}(\\.[0-9]{1,3}){3}/[0-9]{1,2}$", var.admin_cidr)) && var.admin_cidr != "0.0.0.0/0"
    error_message = "admin_cidr must be an IPv4 CIDR such as 203.0.113.10/32, and must not be 0.0.0.0/0."
  }
}
