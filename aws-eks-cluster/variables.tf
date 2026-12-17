variable "cluster_name" {
  type = string
}

variable "cluster_version" {
  type = string
}

variable "private_subnets" {
  type = list(string)
}

variable "vpc_id" {
  type = string
}

variable "environment" {
  type = string
}

variable "additional_security_group_ids" {
  type = string
}

variable "instance_type" {
  type = string
}

variable "worker_count" {
  type        = number
  description = "Fixed desired, minimum, and maximum managed worker count."
  validation {
    condition     = var.worker_count >= 1 && floor(var.worker_count) == var.worker_count
    error_message = "worker_count must be a positive integer."
  }
}

variable "region" {
  type = string
}

variable "controller_image_repo" {
  type = string
}

variable "map_users" {
  description = "Legacy user mappings converted to EKS access entries. system:masters grants AmazonEKSClusterAdminPolicy."
  validation {
    condition     = alltrue(flatten([for user in var.map_users : [for group in user.groups : group == "system:masters" || !startswith(group, "system:")]]))
    error_message = "Access entries support custom groups and the legacy system:masters mapping, but no other system:* groups."
  }
  type = list(object({
    userarn  = string
    username = string
    groups   = list(string)
  }))
}

variable "tags" {
  type = map(string)
}

variable "cluster_creator_principal_arn" {
  description = "Stable IAM user or role ARN granted cluster admin access (not an STS session ARN)."
  type        = string
  default     = null
}

variable "endpoint_public_access_cidrs" {
  description = "CIDRs allowed to access the public Kubernetes API endpoint."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "load_balancer_controller_policy_name" {
  description = "Optional IAM policy name for the controller. A null value uses the IAM module default."
  type        = string
  default     = null
}
