# Wrapper around community eks module
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 20.0"

  cluster_name    = "${var.project_name}-eks"
  cluster_version = var.cluster_version

  vpc_id     = var.vpc_id
  subnet_ids = var.private_subnets

  enable_irsa = true

  eks_managed_node_groups = {
    default = {
      desired_size  = var.desired_size
      min_size      = var.min_size
      max_size      = var.max_size
      instance_types = var.instance_types
    }
  }
}

output "cluster_name"            { value = module.eks.cluster_name }
output "cluster_endpoint"        { value = module.eks.cluster_endpoint }
output "oidc_provider_arn"       { value = module.eks.oidc_provider_arn }
output "node_group_role_arn"     { value = module.eks.eks_managed_node_groups["default"].iam_role_arn }

variable "project_name"    { type = string }
variable "cluster_version" { type = string }
variable "vpc_id"          { type = string }
variable "private_subnets" { type = list(string) }
variable "desired_size"    { type = number }
variable "min_size"        { type = number }
variable "max_size"        { type = number }
variable "instance_types"  { type = list(string) }
