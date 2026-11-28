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