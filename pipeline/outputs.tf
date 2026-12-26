output "pipeline_name" {
  value = aws_codepipeline.this.name
}

output "github_connection_arn" {
  value = aws_codestarconnections_connection.github.arn
}

output "approve_connection" {
  value = "Open the AWS console, search for CodePipeline, then Settings, Connections. Click ${aws_codestarconnections_connection.github.name}, then Update pending connection."
}