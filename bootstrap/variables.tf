variable "region" {
  description = "Same region as the main project."
  type        = string
  default     = "us-east-1"
}

variable "name" {
  description = "Used to name the state bucket and the KMS key."
  type        = string
  default     = "aws-domain-email"
}