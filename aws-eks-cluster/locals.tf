locals {
  cluster_name = "${var.environment}-${var.cluster_name}"

  # EKS access entries reject system:* groups. Preserve legacy masters access
  # through the equivalent AWS-managed cluster admin policy instead.
  access_entries = merge(
    {
      for user in var.map_users : user.userarn => {
        principal_arn     = user.userarn
        user_name         = user.username
        kubernetes_groups = [for group in user.groups : group if group != "system:masters"]
        policy_associations = contains(user.groups, "system:masters") ? {
          admin = {
            policy_arn   = "arn:${data.aws_partition.current.partition}:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
            access_scope = { type = "cluster" }
          }
        } : {}
      } if user.userarn != var.cluster_creator_principal_arn
    },
    var.cluster_creator_principal_arn == null ? {} : {
      creator_admin = {
        principal_arn = var.cluster_creator_principal_arn
        policy_associations = {
          admin = {
            policy_arn   = "arn:${data.aws_partition.current.partition}:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
            access_scope = { type = "cluster" }
          }
        }
      }
    }
  )
}
