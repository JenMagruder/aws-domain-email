output "kms_key_arn" {
  value = aws_kms_key.this.arn
}

output "state_bucket" {
  value = aws_s3_bucket.state.id
}

# Paste this into backend.hcl in the main folder.
output "backend_hcl" {
  value = <<-EOT
    bucket       = "${aws_s3_bucket.state.id}"
    key          = "aws-domain-email/terraform.tfstate"
    region       = "${var.region}"
    encrypt      = true
    kms_key_id   = "${aws_kms_key.this.arn}"
    use_lockfile = true
  EOT
}