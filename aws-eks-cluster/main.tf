module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "21.15.1"

  name               = local.cluster_name
  kubernetes_version = var.cluster_version
  subnet_ids         = var.private_subnets
  vpc_id             = var.vpc_id
  enable_irsa        = true

  # Preserve public access for Terraform runners outside the VPC.
  endpoint_public_access       = true
  endpoint_private_access      = true
  endpoint_public_access_cidrs = var.endpoint_public_access_cidrs
  authentication_mode          = "API"
  access_entries               = local.access_entries
  enabled_log_types            = ["api", "audit", "authenticator"]

  addons = {
    vpc-cni    = { before_compute = true }
    kube-proxy = {}
    coredns    = {}
  }

  eks_managed_node_groups = {
    workers = {
      name                   = "${local.cluster_name}-workers"
      ami_type               = "AL2023_x86_64_STANDARD"
      instance_types         = [var.instance_type]
      min_size               = var.worker_count
      desired_size           = var.worker_count
      max_size               = var.worker_count
      vpc_security_group_ids = compact([var.additional_security_group_ids])
      iam_role_additional_policies = {
        fluentbit        = aws_iam_policy.fluentbit_cloudwatch_access.arn
        cloudwatch_agent = "arn:${data.aws_partition.current.partition}:iam::aws:policy/CloudWatchAgentServerPolicy"
      }
      block_device_mappings = {
        root = {
          device_name = "/dev/xvda"
          ebs = {
            volume_size           = 20
            volume_type           = "gp3"
            encrypted             = true
            delete_on_termination = true
          }
        }
      }
    }
  }

  tags = var.tags
}

module "lb_role" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts"
  version = "6.2.3"

  name                                   = "${var.environment}_${var.cluster_name}_eks_lb"
  policy_name                            = var.load_balancer_controller_policy_name
  use_name_prefix                        = false
  attach_load_balancer_controller_policy = true
  tags                                   = var.tags

  oidc_providers = {
    main = {
      provider_arn               = module.eks.oidc_provider_arn
      namespace_service_accounts = ["kube-system:aws-load-balancer-controller"]
    }
  }
}

resource "helm_release" "lb" {
  name       = "aws-load-balancer-controller"
  repository = "https://aws.github.io/eks-charts"
  version    = "1.14.0"
  chart      = "aws-load-balancer-controller"
  namespace  = "kube-system"
  depends_on = [
    module.lb_role,
    kubernetes_service_account.service-account,
    module.eks.eks_managed_node_groups
  ]

  set {
    name  = "region"
    value = var.region
  }

  set {
    name  = "vpcId"
    value = var.vpc_id
  }

  set {
    name  = "image.repository"
    value = var.controller_image_repo
  }

  set {
    name  = "serviceAccount.create"
    value = "false"
  }

  set {
    name  = "serviceAccount.name"
    value = "aws-load-balancer-controller"
  }

  set {
    name  = "clusterName"
    value = "${var.environment}-${var.cluster_name}"
  }
}

resource "kubernetes_service_account" "service-account" {
  depends_on = [module.eks.access_policy_associations]
  metadata {
    name      = "aws-load-balancer-controller"
    namespace = "kube-system"
    labels = {
      "app.kubernetes.io/name"      = "aws-load-balancer-controller"
      "app.kubernetes.io/component" = "controller"
    }
    annotations = {
      "eks.amazonaws.com/role-arn"               = module.lb_role.arn
      "eks.amazonaws.com/sts-regional-endpoints" = "true"
    }
  }
}

data "aws_partition" "current" {}

data "aws_eks_cluster_auth" "cluster" {
  name = module.eks.cluster_name
}

resource "aws_iam_policy" "fluentbit_cloudwatch_access" {
  name   = "${var.environment}_${var.cluster_name}-fluentbit-cloudwatch-access"
  path   = "/"
  policy = <<EOF
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Effect": "Allow",
            "Action": [
                "cloudwatch:PutMetricData",
                "ec2:DescribeVolumes",
                "ec2:DescribeTags",
                "logs:PutLogEvents",
                "logs:DescribeLogStreams",
                "logs:DescribeLogGroups",
                "logs:CreateLogStream",
                "logs:CreateLogGroup",
                "logs:PutRetentionPolicy"
            ],
            "Resource": "*"
        }
    ]
}
EOF
}
