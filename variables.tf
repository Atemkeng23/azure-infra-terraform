variable "location" {
  description = "Azure region where the resources will be created"
  type        = string
  default     = "swedencentral"
}

variable "project" {
  description = "Short project name used in resource names"
  type        = string
  default     = "taskapi"
}

variable "environment" {
  description = "Environment name"
  type        = string
  default     = "dev"
}

variable "admin_cidr" {
  description = "Public IP range allowed to reach the VM, for example 203.0.113.10/32"
  type        = string

  validation {
    condition     = can(cidrhost(var.admin_cidr, 0)) && var.admin_cidr != "0.0.0.0/0"
    error_message = "admin_cidr must be a valid CIDR and must not open the rules to the whole Internet."
  }
}