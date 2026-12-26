# ---------------------------------------------------------------
# SES receipt rules
# These used to live in the main project. They moved here because
# IAM only accepts "*" for the SES receipt rule actions. If the
# pipeline managed them, its role would need a wildcard. Here, only
# you can change where your mail goes.
#
# The import blocks take over the rules you already built in Part 1.
# Nothing gets deleted or recreated.
# ---------------------------------------------------------------

locals {
  address       = "${var.mailbox}@${var.domain}"
  rule_set_name = "${local.slug}-inbound"
  rule_name     = "forward-${var.mailbox}"
}

import {
  to = aws_ses_receipt_rule_set.main
  id = local.rule_set_name
}

import {
  to = aws_ses_active_receipt_rule_set.main
  id = local.rule_set_name
}

import {
  to = aws_ses_receipt_rule.forward
  id = "${local.rule_set_name}:${local.rule_name}"
}

resource "aws_ses_receipt_rule_set" "main" {
  rule_set_name = local.rule_set_name
}

resource "aws_ses_active_receipt_rule_set" "main" {
  rule_set_name = aws_ses_receipt_rule_set.main.rule_set_name
}

resource "aws_ses_receipt_rule" "forward" {
  name          = local.rule_name
  rule_set_name = aws_ses_receipt_rule_set.main.rule_set_name
  recipients    = [local.address]
  enabled       = true
  scan_enabled  = true
  tls_policy    = "Optional"

  s3_action {
    bucket_name       = local.inbound_bucket
    object_key_prefix = "inbound/"
    position          = 1
  }

  lambda_action {
    function_arn    = "arn:aws:lambda:${var.region}:${local.account_id}:function:${local.function_name}"
    invocation_type = "Event"
    position        = 2
  }
}
