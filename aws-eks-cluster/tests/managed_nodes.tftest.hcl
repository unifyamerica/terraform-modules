# Plan the real upstream modules with mocked APIs to catch provider/module wiring
# failures that wrapper-only overrides cannot detect.
mock_provider "aws" {
  mock_data "aws_partition" {
    defaults = { partition = "aws", dns_suffix = "amazonaws.com" }
  }
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
      arn        = "arn:aws:iam::123456789012:user/creator"
      user_id    = "EXAMPLE"
    }
  }
  mock_data "aws_iam_session_context" {
    defaults = { issuer_arn = "arn:aws:iam::123456789012:user/creator" }
  }
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
  mock_data "aws_eks_addon_version" {
    defaults = { version = "v1.0.0-eksbuild.1" }
  }
  mock_data "aws_ssm_parameter" {
    defaults = { value = "1.34.1-20261001" }
  }
}
mock_provider "kubernetes" {}
mock_provider "helm" {}
mock_provider "tls" {}
mock_provider "time" {}
mock_provider "cloudinit" {}
mock_provider "null" {}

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

run "plans_managed_workers_and_access_entries" {
  command = plan
  assert {
    condition = (
      contains(keys(module.eks.eks_managed_node_groups), "workers") &&
      module.eks.access_entries.creator_admin.principal_arn == var.cluster_creator_principal_arn &&
      length(module.eks.access_entries["arn:aws:iam::123456789012:user/admin"].kubernetes_groups) == 0
    )
    error_message = "The real EKS module must plan managed workers and valid administrator access entries."
  }
}
