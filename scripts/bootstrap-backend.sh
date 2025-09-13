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
# if aws s3api head-bucket --bucket "$TF_BACKEND_BUCKET" 2>/dev/null; then
#   echo "S3 bucket already exists: s3://$TF_BACKEND_BUCKET"
# else
#   echo "Creating S3 bucket in $AWS_REGION..."
#   if [[ "$AWS_REGION" == "us-east-1" ]]; then
#     aws s3api create-bucket \
#       --bucket "$TF_BACKEND_BUCKET" \
#       --region "$AWS_REGION"
#   else
#     aws s3api create-bucket \
#       --bucket "$TF_BACKEND_BUCKET" \
#       --region "$AWS_REGION" \
#       --create-bucket-configuration LocationConstraint="$AWS_REGION"
#   fi

#   aws s3api put-bucket-versioning \
#     --bucket "$TF_BACKEND_BUCKET" \
#     --versioning-configuration Status=Enabled

#   aws s3api put-bucket-encryption \
#     --bucket "$TF_BACKEND_BUCKET" \
#     --server-side-encryption-configuration \
#     '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'

#   echo "Created and secured s3://$TF_BACKEND_BUCKET"
# fi


# # Create S3 bucket (unique name required globally)
# if aws s3api head-bucket --bucket "$TF_BACKEND_BUCKET" 2>/dev/null; then
#   echo "S3 bucket already exists: s3://$TF_BACKEND_BUCKET"
# else
#   aws s3api create-bucket \
#     --bucket "$TF_BACKEND_BUCKET" \
#     --create-bucket-configuration LocationConstraint="$AWS_REGION" \
#     --region "$AWS_REGION"
#   aws s3api put-bucket-versioning --bucket "$TF_BACKEND_BUCKET" --versioning-configuration Status=Enabled
#   aws s3api put-bucket-encryption --bucket "$TF_BACKEND_BUCKET" \
#     --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
#   echo "Created and secured s3://$TF_BACKEND_BUCKET"
# fi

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
# bucket  = \"$TF_BACKEND_BUCKET\"
# key     = \"$TF_BACKEND_KEY\"
region  = \"$AWS_REGION\"
dynamodb_table = \"$TF_BACKEND_DDB_TABLE\"
"
