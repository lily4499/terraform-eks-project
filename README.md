# Terraform EKS (Modules + Remote State)

Provision an Amazon EKS cluster using Terraform with:
- Remote state: S3 (+ DynamoDB lock)
- Modules: local wrappers around official community modules

## Quick start
```bash
# 1) backend
./scripts/bootstrap-backend.sh

# 2) init with backend
terraform init -backend-config=backend.hcl

# 3) plan/apply
terraform plan -out tfplan
terraform apply tfplan

# 4) connect
./scripts/eks-kubeconfig.sh

# 5) verify
kubectl get nodes -o wide


--------------------------

-------------------------
/ It includes CLI steps and all the Terraform files to provision EKS using **modules** with a **remote S3+DynamoDB backend**, then connect with `kubectl`, and finally push to GitHub.

---

# 0) Folder layout

```
terraform-eks/
├─ backend.hcl
├─ .gitignore
├─ README.md
├─ main.tf
├─ providers.tf
├─ variables.tf
├─ outputs.tf
├─ versions.tf
├─ scripts/
│  ├─ bootstrap-backend.sh
│  └─ eks-kubeconfig.sh
└─ modules/
   ├─ network/        # wrapper around terraform-aws-modules/vpc
   │  └─ main.tf
   └─ eks/            # wrapper around terraform-aws-modules/eks
      └─ main.tf
```

---

# 1) Bootstrap the remote backend (one-time)

You **cannot** create the backend inside Terraform for the same state it will use. Create the S3 bucket + DynamoDB table first.

## `scripts/bootstrap-backend.sh`

```bash
#!/usr/bin/env bash
set -euo pipefail

# --- EDIT THESE OR PASS IN AS ENVS ---
: "${AWS_REGION:=us-east-1}"
: "${TF_BACKEND_BUCKET:=mycompany-tfstate-eks-demo}"
: "${TF_BACKEND_DDB_TABLE:=tfstate-locks}"
: "${TF_BACKEND_KEY:=eks/cluster.tfstate}"

echo "Using region: $AWS_REGION"
aws configure get region >/dev/null || aws configure set region "$AWS_REGION"

# Create S3 bucket (unique name required globally)
if aws s3api head-bucket --bucket "$TF_BACKEND_BUCKET" 2>/dev/null; then
  echo "S3 bucket already exists: s3://$TF_BACKEND_BUCKET"
else
  aws s3api create-bucket \
    --bucket "$TF_BACKEND_BUCKET" \
    --create-bucket-configuration LocationConstraint="$AWS_REGION" \
    --region "$AWS_REGION"
  aws s3api put-bucket-versioning --bucket "$TF_BACKEND_BUCKET" --versioning-configuration Status=Enabled
  aws s3api put-bucket-encryption --bucket "$TF_BACKEND_BUCKET" \
    --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
  echo "Created and secured s3://$TF_BACKEND_BUCKET"
fi

# Create DynamoDB table for state locking
if aws dynamodb describe-table --table-name "$TF_BACKEND_DDB_TABLE" >/dev/null 2>&1; then
  echo "DynamoDB table already exists: $TF_BACKEND_DDB_TABLE"
else
  aws dynamodb create-table \
    --table-name "$TF_BACKEND_DDB_TABLE" \
    --attribute-definitions AttributeName=LockID,AttributeType=S \
    --key-schema AttributeName=LockID,KeyType=HASH \
    --billing-mode PAY_PER_REQUEST
  echo "Created DynamoDB table: $TF_BACKEND_DDB_TABLE"
fi

echo "Done. Use these in backend.hcl:
bucket  = \"$TF_BACKEND_BUCKET\"
key     = \"$TF_BACKEND_KEY\"
region  = \"$AWS_REGION\"
dynamodb_table = \"$TF_BACKEND_DDB_TABLE\"
"
```

Make it executable and run:

```bash
cd terraform-eks
chmod +x scripts/bootstrap-backend.sh
AWS_REGION=us-east-1 TF_BACKEND_BUCKET=my-unique-tfstate-bucket-1234 TF_BACKEND_DDB_TABLE=tfstate-locks TF_BACKEND_KEY=eks/cluster.tfstate \
./scripts/bootstrap-backend.sh
```

or

```bash
export TF_BACKEND_BUCKET=mycompany-tfstate-eks-demo   # or your unique bucket name
export AWS_REGION=us-east-1

# sanity check
printf 'BUCKET=[%s]\nREGION=[%s]\n' "$TF_BACKEND_BUCKET" "$AWS_REGION"

# now this will work (no LocationConstraint in us-east-1)
aws s3api create-bucket --bucket "$TF_BACKEND_BUCKET" --region "$AWS_REGION"


```

## `backend.hcl`

```hcl
bucket         = "my-unique-tfstate-bucket-1234"
key            = "eks/cluster.tfstate"
region         = "us-east-1"
dynamodb_table = "tfstate-locks"
encrypt        = true
```

---

# 2) Terraform files (modules + root)

## `versions.tf`

```hcl
terraform {
  required_version = ">= 1.6.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.29"
    }
  }
  backend "s3" {}
}
```

## `providers.tf`

```hcl
provider "aws" {
  region = var.aws_region
}

# (Optional) Kubernetes provider if you want to create K8s resources with TF later.
# It’s configured only after cluster exists; commonly set via null until apply,
# or use a separate workspace. For simplicity we leave it configured by data below.
data "aws_eks_cluster" "this" {
  name = module.eks.cluster_name
}

data "aws_eks_cluster_auth" "this" {
  name = module.eks.cluster_name
}

provider "kubernetes" {
  host                   = try(data.aws_eks_cluster.this.endpoint, null)
  cluster_ca_certificate = try(base64decode(data.aws_eks_cluster.this.certificate_authority[0].data), null)
  token                  = try(data.aws_eks_cluster_auth.this.token, null)
  # You can also use exec auth with aws-iam-authenticator if preferred.
}
```

## `variables.tf`

```hcl
variable "project_name" {
  type        = string
  default     = "eks-demo"
  description = "Project/cluster prefix."
}

variable "aws_region" {
  type        = string
  default     = "us-east-1"
}

variable "vpc_cidr" {
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidrs" {
  type        = list(string)
  default     = ["10.0.0.0/20", "10.0.16.0/20"]
}

variable "private_subnet_cidrs" {
  type        = list(string)
  default     = ["10.0.32.0/20", "10.0.48.0/20"]
}

variable "eks_version" {
  type        = string
  default     = "1.30"
}

variable "desired_size" {
  type        = number
  default     = 2
}

variable "min_size" {
  type        = number
  default     = 2
}

variable "max_size" {
  type        = number
  default     = 4
}

variable "instance_types" {
  type        = list(string)
  default     = ["t3.medium"]
}
```

## `outputs.tf`

```hcl
output "cluster_name" {
  value = module.eks.cluster_name
}

output "cluster_endpoint" {
  value = module.eks.cluster_endpoint
}

output "cluster_oidc_provider_arn" {
  value = module.eks.oidc_provider_arn
}

output "node_group_role_arn" {
  value = module.eks.node_group_role_arn
}

output "vpc_id" {
  value = module.network.vpc_id
}

output "private_subnets" {
  value = module.network.private_subnets
}

output "public_subnets" {
  value = module.network.public_subnets
}
```

## `main.tf`

```hcl
module "network" {
  source               = "./modules/network"
  project_name         = var.project_name
  vpc_cidr             = var.vpc_cidr
  public_subnet_cidrs  = var.public_subnet_cidrs
  private_subnet_cidrs = var.private_subnet_cidrs
}

module "eks" {
  source          = "./modules/eks"
  project_name    = var.project_name
  cluster_version = var.eks_version
  vpc_id          = module.network.vpc_id
  private_subnets = module.network.private_subnets

  desired_size   = var.desired_size
  min_size       = var.min_size
  max_size       = var.max_size
  instance_types = var.instance_types
}
```

---

## Local wrapper modules

### `modules/network/main.tf`

```hcl
# Wrapper around community vpc module
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 5.0"

  name = "${var.project_name}-vpc"
  cidr = var.vpc_cidr

  azs             = slice(data.aws_availability_zones.available.names, 0, 2)
  public_subnets  = var.public_subnet_cidrs
  private_subnets = var.private_subnet_cidrs

  enable_nat_gateway   = true
  single_nat_gateway   = true
  enable_dns_hostnames = true
  enable_dns_support   = true
}

data "aws_availability_zones" "available" {}

output "vpc_id"          { value = module.vpc.vpc_id }
output "public_subnets"  { value = module.vpc.public_subnets }
output "private_subnets" { value = module.vpc.private_subnets }

variable "project_name"         { type = string }
variable "vpc_cidr"             { type = string }
variable "public_subnet_cidrs"  { type = list(string) }
variable "private_subnet_cidrs" { type = list(string) }
```

### `modules/eks/main.tf`

```hcl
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
```

---

## `.gitignore`

```gitignore
# Terraform
.terraform/
*.tfstate
*.tfstate.*
crash.log
override.tf
override.tf.json
*.override.tf
*.override.tf.json
.terraform.lock.hcl

# Local files
*.zip
*.log
*.tmp
.DS_Store
```

## `README.md` (short)

````md
# Terraform EKS (Modules + Remote State)

Provision an Amazon EKS cluster using Terraform with:
- Remote state: S3 (+ DynamoDB lock)
- Modules: local wrappers around official community modules

## Quick start
```bash
# 1) backend
./scripts/bootstrap-backend.sh

# 2) init with backend
terraform init -backend-config=backend.hcl

# 3) plan/apply
terraform plan -out tfplan
terraform apply tfplan

# 4) connect
./scripts/eks-kubeconfig.sh

# 5) verify
kubectl get nodes -o wide
````

````

---

# 3) Apply Terraform

Initialize with your backend:
```bash
cd terraform-eks
terraform init -backend-config=backend.hcl
````

Review and apply:

```bash
terraform plan -out tfplan
terraform apply tfplan
# or simply: terraform apply -auto-approve
```

When complete, grab outputs:

```bash
terraform output
terraform output cluster_name
```

---

# 4) Connect with `kubectl`

## `scripts/eks-kubeconfig.sh`

```bash
#!/usr/bin/env bash
set -euo pipefail

: "${AWS_REGION:=us-east-1}"

CLUSTER_NAME="$(terraform output -raw cluster_name)"
echo "Updating kubeconfig for cluster: $CLUSTER_NAME"
aws eks update-kubeconfig --name "$CLUSTER_NAME" --region "$AWS_REGION"

kubectl cluster-info
kubectl get nodes -o wide
```

Make it executable and run:

```bash
chmod +x scripts/eks-kubeconfig.sh
./scripts/eks-kubeconfig.sh
```

---

# TROUBLESHOOTING 1
Option A — enable the public endpoint (fastest)

Restrict it to your IP for safety.


```bash

REGION=us-east-1
CLUSTER=eks-demo-eks
MYIP=$(curl -s https://checkip.amazonaws.com | tr -d '\n')

aws eks update-cluster-config --region "$REGION" --name "$CLUSTER" \
  --resources-vpc-config endpointPublicAccess=true,publicAccessCidrs='["'"$MYIP"'/32"]'

```
---
# TRPOBLESHOOYING 2

E0913 ... is just the k8s client’s date-stamped error prefix. You’re still hitting the same 401 (need credentials) path. Do this exact sequence to fix it end-to-end:

One-shot fix 

```bash

# Vars
export REGION=us-east-1
export CLUSTER=eks-demo-eks
export KUBECONFIG=~/.kube/eks-demo-kubeconfig
ACCOUNT=637423529262

# 1) Ensure the API endpoint is reachable from *your* IP
MYIP=$(curl -s https://checkip.amazonaws.com | tr -d '\n')
aws eks update-cluster-config --region "$REGION" --name "$CLUSTER" \
  --resources-vpc-config endpointPublicAccess=true,endpointPrivateAccess=true,publicAccessCidrs='["'"$MYIP"'/32"]'

# 2) Rebuild kubeconfig that uses AWS exec for tokens (write to a *dedicated* file)
aws eks update-kubeconfig --region "$REGION" --name "$CLUSTER" --alias "$CLUSTER" --kubeconfig "$KUBECONFIG"

# 3) Grant your principal cluster-admin (EKS Access Entries)
aws eks create-access-entry --region "$REGION" --cluster-name "$CLUSTER" \
  --principal-arn arn:aws:iam::$ACCOUNT:root --type STANDARD || true

aws eks associate-access-policy --region "$REGION" --cluster-name "$CLUSTER" \
  --principal-arn arn:aws:iam::$ACCOUNT:root \
  --policy-arn arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy \
  --access-scope type=cluster || true

# 4) Clear local kube cache and use the right context
rm -rf ~/.kube/cache ~/.kube/http-cache
kubectl --kubeconfig "$KUBECONFIG" config use-context "$CLUSTER"

# 5) Smoke tests
aws eks get-token --region "$REGION" --cluster-name "$CLUSTER" >/dev/null && echo "Token OK"
kubectl --kubeconfig "$KUBECONFIG" cluster-info
kubectl --kubeconfig "$KUBECONFIG" get nodes -o wide

```

---

# 5) Push code to GitHub

```bash
# inside terraform-eks/
git init
git add .
git commit -m "Terraform EKS: modules + remote backend"
gh repo create yourname/terraform-eks --public --source=. --remote=origin --push
# or manually:
# git remote add origin https://github.com/yourname/terraform-eks.git
# git push -u origin main
```

---

# 6) Store scripts & outputs

* Keep **`backend.hcl`**, **`scripts/`**, and **`terraform.tfstate`** *out* of commits where appropriate.
  (State is remote, so only the local lock file `.terraform.lock.hcl` is needed in Git.)
* Capture `terraform output -json > outputs.json` for documentation:

```bash
terraform output -json > outputs.json
git add outputs.json
git commit -m "Add Terraform outputs snapshot"
git push
```

---

## Clean up (avoid cost)

```bash
terraform destroy
# Then optionally delete the backend resources (final step, not before destroy):
aws s3 rm s3://my-unique-tfstate-bucket-1234 --recursive
aws s3api delete-bucket --bucket my-unique-tfstate-bucket-1234
aws dynamodb delete-table --table-name tfstate-locks
```

---

## What you’ll show in the video

1. Run `bootstrap-backend.sh`
2. `terraform init -backend-config=backend.hcl`
3. `terraform apply` and watch EKS + node group come up
4. `./scripts/eks-kubeconfig.sh` then `kubectl get nodes`
5. Push repo to GitHub and show `outputs.json`


