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

variable "subnet_id" {
  type = string
}

variable "vm_size" {
  type = string
}

variable "ssh_public_key" {
  description = "Content of the SSH public key"
  type        = string
}

variable "api_image" {
  description = "Container image to run, pinned to a commit tag"
  type        = string
}
