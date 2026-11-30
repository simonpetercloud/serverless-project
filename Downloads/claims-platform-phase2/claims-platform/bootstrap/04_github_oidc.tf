# =============================================================================
# bootstrap/04_github_oidc.tf: let GitHub Actions deploy WITHOUT stored passwords
#
# HOW OIDC WORKS, in plain words:
#   1. When a workflow runs, GitHub hands it a short-lived signed token that says
#      "I am a run of repo X, on branch Y".
#   2. AWS is told (below) to trust tokens signed by GitHub.
#   3. The IAM role below says "anyone holding a GitHub token for MY repo may
#      become this role".
# Result: no AWS access keys stored in GitHub, nothing long-lived to leak.
# =============================================================================

import {
  to = aws_iam_openid_connect_provider.github
  id = "arn:aws:iam::130661417283:oidc-provider/token.actions.githubusercontent.com"
}

# Tells AWS "tokens issued by GitHub Actions are trusted identities".
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"] # the "audience" the token must be meant for
}

locals {
  repo_path = "${var.github_org}/${var.github_repo}"

  # GitHub puts a "subject" (sub) in the token describing what kind of run it is.
  # Only these subjects may assume the role. A missing entry here causes the
  # "not authorized to assume role" error in the pipeline.
  allowed_subjects = [
    "repo:${local.repo_path}:pull_request",                          # the plan job on pull requests
    "repo:${local.repo_path}:ref:refs/heads/main",                   # jobs on main with no environment
    "repo:${local.repo_path}:environment:${var.github_environment}", # the apply job (uses environment: dev)
  ]
}

# The "trust policy": WHO is allowed to become this role.
data "aws_iam_policy_document" "github_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    # The token must be meant for AWS...
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    # ...and must come from YOUR repo (one of the subjects listed above).
    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = local.allowed_subjects
    }
  }
}

# The role GitHub Actions will use. Its ARN goes into the AWS_ROLE_ARN secret.
resource "aws_iam_role" "github_deploy" {
  name               = "${var.project_name}-github-deploy"
  assume_role_policy = data.aws_iam_policy_document.github_trust.json
}

# WHAT the role may do once assumed. Admin is easy but broad; narrow it later.
resource "aws_iam_role_policy_attachment" "github_deploy" {
  role       = aws_iam_role.github_deploy.name
  policy_arn = var.deploy_role_policy_arn
}
