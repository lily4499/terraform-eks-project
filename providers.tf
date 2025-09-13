provider "aws" {
  region = var.aws_region
}

# (Optional) Kubernetes provider if you want to create K8s resources with TF later.
# It’s configured only after cluster exists; commonly set via null until apply,
# or use a separate workspace. For simplicity we leave it configured by data below.

data "aws_eks_cluster" "this" {
  name = module.eks.cluster_name
  depends_on = [module.eks]  # ensures read happens after create
}

data "aws_eks_cluster_auth" "this" {
  name = module.eks.cluster_name
  depends_on = [module.eks]
}

provider "kubernetes" {
  host                   = try(data.aws_eks_cluster.this.endpoint, null)
  cluster_ca_certificate = try(base64decode(data.aws_eks_cluster.this.certificate_authority[0].data), null)
  token                  = try(data.aws_eks_cluster_auth.this.token, null)
  # You can also use exec auth with aws-iam-authenticator if preferred.
}
