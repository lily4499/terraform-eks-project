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
  default     = 1
}

variable "min_size" {
  type        = number
  default     = 1
}

variable "max_size" {
  type        = number
  default     = 2
}

variable "instance_types" {
  type        = list(string)
  default     = ["t3.medium"]
}
