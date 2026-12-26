# Use the same values as your main terraform.tfvars.

variable "region" {
  description = "Same region as the main project."
  type        = string
  default     = "us-east-1"
}

variable "domain" {
  description = "Same as the main project."
  type        = string
}

variable "mailbox" {
  description = "Same as the main project."
  type        = string
}

variable "forward_to" {
  description = "Same as the main project."
  type        = string
}

variable "brand" {
  description = "Same as the main project."
  type        = string
  default     = "MyDomain"
}

variable "github_repo" {
  description = "Your copy of the repo on GitHub, like yourname/aws-domain-email."
  type        = string
}

variable "branch" {
  description = "The branch that triggers the pipeline."
  type        = string
  default     = "main"
}

variable "approval_email" {
  description = "Where the pipeline sends the approve or reject email."
  type        = string
}

variable "terraform_version" {
  description = "Terraform version the pipeline installs. Use the same version you run locally, or newer."
  type        = string
}

variable "state_name" {
  description = "The name you used in the bootstrap. Leave the default unless you changed it there."
  type        = string
  default     = "aws-domain-email"
}

variable "state_key" {
  description = "The key from your backend.hcl."
  type        = string
  default     = "aws-domain-email/terraform.tfstate"
}

variable "extra_tf_vars" {
  description = "Any other values from your main terraform.tfvars, like retention_days. Names without the TF_VAR_ part."
  type        = map(string)
  default     = {}
}