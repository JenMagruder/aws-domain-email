locals {
  # CodeBuild gets your values as environment variables, since
  # terraform.tfvars and backend.hcl never go to GitHub.
  build_env = merge(
    {
      TF_VERSION        = var.terraform_version
      TF_STATE_BUCKET   = "${var.state_name}-tfstate-${local.account_id}"
      TF_STATE_KEY      = var.state_key
      TF_STATE_KMS_KEY  = local.kms_arn
      TF_VAR_region     = var.region
      TF_VAR_domain     = var.domain
      TF_VAR_mailbox    = var.mailbox
      TF_VAR_forward_to = var.forward_to
      TF_VAR_brand      = var.brand
      TF_IN_AUTOMATION  = "true"
      TF_INPUT          = "false"
    },
    { for k, v in var.extra_tf_vars : "TF_VAR_${k}" => v },
  )
}

# ---------------------------------------------------------------
# CodeBuild: one project for plan, one for apply
# ---------------------------------------------------------------

resource "aws_cloudwatch_log_group" "plan" {
  name              = "/aws/codebuild/${local.name}-plan"
  retention_in_days = 30
}

resource "aws_cloudwatch_log_group" "apply" {
  name              = "/aws/codebuild/${local.name}-apply"
  retention_in_days = 30
}

resource "aws_codebuild_project" "plan" {
  name           = "${local.name}-plan"
  service_role   = aws_iam_role.deploy.arn
  encryption_key = local.kms_arn
  build_timeout  = 20

  artifacts {
    type = "CODEPIPELINE"
  }

  source {
    type      = "CODEPIPELINE"
    buildspec = "buildspec/plan.yml"
  }

  environment {
    compute_type = "BUILD_GENERAL1_SMALL"
    image        = "aws/codebuild/amazonlinux-x86_64-standard:5.0"
    type         = "LINUX_CONTAINER"

    dynamic "environment_variable" {
      for_each = local.build_env
      content {
        name  = environment_variable.key
        value = environment_variable.value
      }
    }
  }

  logs_config {
    cloudwatch_logs {
      group_name = aws_cloudwatch_log_group.plan.name
    }
  }
}

resource "aws_codebuild_project" "apply" {
  name           = "${local.name}-apply"
  service_role   = aws_iam_role.deploy.arn
  encryption_key = local.kms_arn
  build_timeout  = 20

  artifacts {
    type = "CODEPIPELINE"
  }

  source {
    type      = "CODEPIPELINE"
    buildspec = "buildspec/apply.yml"
  }

  environment {
    compute_type = "BUILD_GENERAL1_SMALL"
    image        = "aws/codebuild/amazonlinux-x86_64-standard:5.0"
    type         = "LINUX_CONTAINER"

    dynamic "environment_variable" {
      for_each = local.build_env
      content {
        name  = environment_variable.key
        value = environment_variable.value
      }
    }
  }

  logs_config {
    cloudwatch_logs {
      group_name = aws_cloudwatch_log_group.apply.name
    }
  }
}

# ---------------------------------------------------------------
# The pipeline
# Push to GitHub, plan, you approve, apply the exact plan you approved.
# ---------------------------------------------------------------

resource "aws_codepipeline" "this" {
  name          = local.name
  role_arn      = aws_iam_role.pipeline.arn
  pipeline_type = "V2"

  artifact_store {
    location = aws_s3_bucket.artifacts.id
    type     = "S3"

    encryption_key {
      id   = local.kms_arn
      type = "KMS"
    }
  }

  stage {
    name = "Source"

    action {
      name             = "Source"
      category         = "Source"
      owner            = "AWS"
      provider         = "CodeStarSourceConnection"
      version          = "1"
      output_artifacts = ["source"]

      configuration = {
        ConnectionArn    = aws_codestarconnections_connection.github.arn
        FullRepositoryId = var.github_repo
        BranchName       = var.branch
      }
    }
  }

  stage {
    name = "Plan"

    action {
      name             = "Plan"
      category         = "Build"
      owner            = "AWS"
      provider         = "CodeBuild"
      version          = "1"
      input_artifacts  = ["source"]
      output_artifacts = ["plan"]

      configuration = {
        ProjectName = aws_codebuild_project.plan.name
      }
    }
  }

  stage {
    name = "Approve"

    action {
      name     = "Approve"
      category = "Approval"
      owner    = "AWS"
      provider = "Manual"
      version  = "1"

      configuration = {
        NotificationArn = aws_sns_topic.approval.arn
        CustomData      = "Read the plan in the Plan stage logs before you approve."
      }
    }
  }

  stage {
    name = "Apply"

    action {
      name            = "Apply"
      category        = "Build"
      owner           = "AWS"
      provider        = "CodeBuild"
      version         = "1"
      input_artifacts = ["plan"]

      configuration = {
        ProjectName = aws_codebuild_project.apply.name
      }
    }
  }

  depends_on = [aws_iam_role_policy.pipeline]
}