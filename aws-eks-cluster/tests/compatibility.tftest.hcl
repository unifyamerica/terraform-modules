# No AWS or Kubernetes API calls. Exercise the wrapper's migration behavior.
mock_provider "aws" {
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
}
mock_provider "kubernetes" {}
mock_provider "helm" {}

override_module {
  target = module.eks
  outputs = {
    cluster_name                       = "staging-eagle"
    cluster_endpoint                   = "https://eks.example.invalid"
    cluster_certificate_authority_data = "dGVzdC1vbmx5"
    cluster_security_group_id          = "sg-0123456789abcdef0"
    node_security_group_id             = "sg-0123456789abcdef1"
    oidc_provider_arn                  = "arn:aws:iam::123456789012:oidc-provider/oidc.eks.us-west-2.amazonaws.com/id/EXAMPLE"
    access_policy_associations         = {}
    eks_managed_node_groups = {
      workers = { iam_role_arn = "arn:aws:iam::123456789012:role/staging-eagle-workers" }
    }
  }
}

override_module {
  target  = module.lb_role
  outputs = { arn = "arn:aws:iam::123456789012:role/staging_eagle_eks_lb" }
}

variables {
  cluster_name                  = "eagle"
  cluster_version               = "1.34"
  private_subnets               = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
  vpc_id                        = "vpc-0123456789abcdef0"
  environment                   = "staging"
  additional_security_group_ids = "sg-0123456789abcdef2"
  instance_type                 = "t3.large"
  worker_count                  = 1
  region                        = "us-west-2"
  controller_image_repo         = "public.ecr.aws/eks/aws-load-balancer-controller"
  cluster_creator_principal_arn = "arn:aws:iam::123456789012:user/creator"
  map_users = [
    { userarn = "arn:aws:iam::123456789012:user/admin", username = "admin", groups = ["system:masters"] },
    { userarn = "arn:aws:iam::123456789012:user/reader", username = "reader", groups = ["readers"] },
    { userarn = "arn:aws:iam::123456789012:user/creator", username = "creator", groups = ["system:masters"] }
  ]
  tags = {}
}

run "preserves_admin_access_without_reserved_groups" {
  command = plan
  assert {
    condition = (
      length(local.access_entries) == 3 &&
      length(local.access_entries["arn:aws:iam::123456789012:user/admin"].kubernetes_groups) == 0 &&
      local.access_entries["arn:aws:iam::123456789012:user/admin"].policy_associations.admin.policy_arn == "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy" &&
      local.access_entries.creator_admin.principal_arn == var.cluster_creator_principal_arn &&
      local.access_entries.creator_admin.policy_associations.admin.access_scope.type == "cluster"
    )
    error_message = "Legacy masters and the deduplicated creator must retain cluster admin through EKS access policies."
  }
  assert {
    condition = (
      length(local.access_entries["arn:aws:iam::123456789012:user/reader"].kubernetes_groups) == 1 &&
      contains(local.access_entries["arn:aws:iam::123456789012:user/reader"].kubernetes_groups, "readers") &&
      length(local.access_entries["arn:aws:iam::123456789012:user/reader"].policy_associations) == 0
    )
    error_message = "Custom RBAC groups must be preserved without granting admin access."
  }
  assert {
    condition = (
      output.cluster_id == "staging-eagle" &&
      output.worker_security_group_id == "sg-0123456789abcdef1" &&
      output.worker_iam_role_arn == "arn:aws:iam::123456789012:role/staging-eagle-workers" &&
      output.config_map_aws_auth == null
    )
    error_message = "Legacy outputs must map to the new cluster name, node security group, and managed node role."
  }
  assert {
    condition = (
      yamldecode(output.kubectl_config).users[0].user.exec.command == "aws" &&
      yamldecode(output.kubectl_config).users[0].user.exec.args == ["eks", "get-token", "--cluster-name", "staging-eagle", "--region", "us-west-2"] &&
      yamldecode(output.kubectl_config).clusters[0].cluster.server == "https://eks.example.invalid"
    )
    error_message = "Kubeconfig must generate renewable credentials for the correct cluster and region."
  }
}

run "rejects_reserved_groups" {
  command = plan
  variables {
    map_users = [{ userarn = "arn:aws:iam::123456789012:user/reader", username = "reader", groups = ["system:nodes"] }]
  }
  expect_failures = [var.map_users]
}

run "rejects_zero_workers" {
  command = plan
  variables { worker_count = 0 }
  expect_failures = [var.worker_count]
}

run "supports_callers_without_a_creator_override" {
  command = plan
  variables { cluster_creator_principal_arn = null }
  assert {
    condition     = length(local.access_entries) == 3 && !contains(keys(local.access_entries), "creator_admin")
    error_message = "Omitting the creator override must retain all explicit legacy users without adding an implicit admin."
  }
}
