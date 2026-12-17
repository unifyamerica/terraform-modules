# EKS cluster

Creates an EKS cluster with AL2023 x86-64 managed workers, core VPC CNI,
kube-proxy and CoreDNS add-ons, IAM roles for service accounts, and the AWS Load
Balancer Controller. Requires Terraform >= 1.5.7, AWS provider >= 6.28 and < 7,
Kubernetes provider 2.37.x or compatible 2.x, and Helm provider 2.17.x.

Pinned dependencies:

- `terraform-aws-modules/eks/aws` 21.15.1
- `terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts` 6.2.3
- AWS Load Balancer Controller chart 1.14.0 (controller v2.14.0)

Supply the caller's AWS, Kubernetes, and Helm providers. The latter two should
use the cluster endpoint/CA outputs and AWS CLI exec authentication, rather than
a static short-lived token, during long deployments.

## Inputs and behavior

Set `load_balancer_controller_policy_name` to keep an existing controller IAM policy name or give each installation a distinct name. When omitted, the IAM module selects its default name.

The cluster name is `${environment}-${cluster_name}`. Existing VPC and private
subnet IDs are required. `instance_type` must be compatible with x86-64 AL2023.
`worker_count` is a positive integer and sets fixed minimum, desired, and maximum
managed node counts. `additional_security_group_ids` retains the legacy string
input for one extra worker security group; an empty string attaches none. Workers
use encrypted 20 GiB gp3 root volumes. Their IAM role retains the legacy Fluent
Bit and CloudWatch agent policies; no application log agent is installed.

`map_users` retains its list of `{userarn, username, groups}` objects. Each user
gets an EKS access entry. Custom Kubernetes groups are retained for caller-managed
RBAC. `system:masters` is converted to the cluster-wide
`AmazonEKSClusterAdminPolicy`; other `system:*` groups are rejected because EKS
access entries cannot use reserved group names. `cluster_creator_principal_arn`
optionally grants the same admin policy to a stable IAM user/role ARN. A creator
also present in `map_users` gets one entry. No implicit admin access is granted to
whichever identity happens to run Terraform; use one of the configured principals.

Cluster authentication uses `API`, not the `aws-auth` ConfigMap. API, audit and
authenticator control-plane logs are enabled. Both private and public API
endpoints are enabled. `endpoint_public_access_cidrs` defaults to `0.0.0.0/0`,
preserving the legacy public endpoint behavior; callers can supply runner CIDRs.
`region`, `controller_image_repo`, and `tags` retain their existing meanings.

## Outputs

`kms_key_arn` and `oidc_provider_arn` identify the cluster key and identity provider for scoped IAM permissions.

Legacy output names are retained. `cluster_id` returns the cluster **name** (the
modern upstream `cluster_id` is for Outposts). `worker_security_group_id` returns
the shared node security group and `worker_iam_role_arn` returns the managed
workers' role. Endpoint and CA outputs come directly from the cluster.
`kubectl_config` generates a kubeconfig using `aws eks get-token`.
`aws_eks_cluster_token` remains a sensitive compatibility output but should not
be used as a long-lived credential. `config_map_aws_auth` is deprecated and null.

## New cluster bootstrap

The wrapper includes Kubernetes and Helm resources, which require a running
cluster. From the calling root, first review and apply an AWS-only targeted plan:

```sh
terraform init -upgrade
terraform plan -target=module.eks_cluster.module.eks -out=/tmp/eks-bootstrap.tfplan
terraform apply /tmp/eks-bootstrap.tfplan
terraform plan -out=/tmp/eks-full.tfplan
terraform apply /tmp/eks-full.tfplan
```

The example assumes the caller names this wrapper `eks_cluster`. The first target
creates the cluster, managed nodes, access entries and core add-ons. The full
apply creates the controller IAM role, service account and Helm release, plus
caller resources. AWS CLI credentials must identify a configured administrator.

## Existing clusters: breaking migration

This replaces upstream EKS module 17.24.0 and unmanaged launch-configuration
workers. It is intended for new clusters. Existing deployments require a separate
state and workload migration review; changing the version and applying directly
is not supported. There are no blanket state moves for old workers: launch
configurations/autoscaling groups and managed node groups are different resources.

Review each upstream migration guide, protect the existing control plane, preserve
or import IAM/security-group state as appropriate, migrate administrators while
legacy access is still available, and create/drain worker pools in stages. An
existing cluster may need `API_AND_CONFIG_MAP` during that transition before
switching to `API`. Upgrade controller CRDs separately when upgrading an existing
Helm release; Helm does not automatically upgrade installed CRDs.

- [v18 migration](https://github.com/terraform-aws-modules/terraform-aws-eks/blob/v18.0.0/docs/UPGRADE-18.0.md)
- [v19 migration](https://github.com/terraform-aws-modules/terraform-aws-eks/blob/v19.0.0/docs/UPGRADE-19.0.md)
- [v20 migration](https://github.com/terraform-aws-modules/terraform-aws-eks/blob/v20.0.0/docs/UPGRADE-20.0.md)
- [v21 migration](https://github.com/terraform-aws-modules/terraform-aws-eks/blob/v21.15.1/docs/UPGRADE-21.0.md)
- [AL2 to AL2023](https://docs.aws.amazon.com/eks/latest/userguide/al2023.html)

## Validation

```sh
terraform init -backend=false
terraform validate
terraform test
```

Mocked tests exercise admin access translation, creator deduplication, custom
RBAC preservation, compatibility outputs, renewable kubeconfig credentials, and
invalid worker/group inputs. A separate mocked plan exercises the actual upstream
EKS and IAM modules, including managed nodes and access entries. These tests do
not call AWS or Kubernetes APIs. They require
Terraform >= 1.7. Validate the calling roots as well; real AWS plans and reviewed
bootstrap applies are still required to verify account/network prerequisites.
