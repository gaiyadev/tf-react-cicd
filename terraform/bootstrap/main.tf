# One-time setup, applied from your machine: GitHub OIDC provider and CI roles.
terraform {
  required_version = ">= 1.11"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  backend "s3" {
    bucket       = "tf-generic-state-bucket"
    key          = "tf-app-cicd/bootstrap/terraform.tfstate"
    region       = "us-east-2"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = "us-east-2"

  default_tags {
    tags = { Project = var.project, ManagedBy = "terraform" }
  }
}

variable "project" {
  type    = string
  default = "tf-app-cicd"
}

variable "github_subject_prefix" {
  description = "Start of the OIDC subject, e.g. repo:owner/name or, for newer repos, repo:owner@123/name@456"
  type        = string
}

data "aws_caller_identity" "current" {}

locals {
  state_bucket = "arn:aws:s3:::tf-generic-state-bucket"
  state_object = "${local.state_bucket}/${var.project}/dev/terraform.tfstate"
  site_bucket  = "arn:aws:s3:::${var.project}-dev-${data.aws_caller_identity.current.account_id}"

  # Which GitHub event may assume which role
  roles = {
    plan   = "${var.github_subject_prefix}:pull_request"
    deploy = "${var.github_subject_prefix}:environment:dev"
  }
}

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_policy_document" "trust" {
  for_each = local.roles

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = [each.value]
    }
  }
}

resource "aws_iam_role" "ci" {
  for_each = local.roles

  name               = "${var.project}-${each.key}"
  assume_role_policy = data.aws_iam_policy_document.trust[each.key].json
}

data "aws_iam_policy_document" "plan" {
  statement {
    actions   = ["s3:ListBucket"]
    resources = [local.state_bucket]
  }

  statement {
    actions   = ["s3:GetObject"]
    resources = [local.state_object]
  }

  statement {
    actions   = ["s3:Get*", "s3:ListBucket"]
    resources = [local.site_bucket, "${local.site_bucket}/*"]
  }

  statement {
    actions   = ["cloudfront:Get*", "cloudfront:List*"]
    resources = ["*"]
  }
}

data "aws_iam_policy_document" "deploy" {
  source_policy_documents = [data.aws_iam_policy_document.plan.json]

  statement {
    actions   = ["s3:PutObject"]
    resources = [local.state_object]
  }

  statement {
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${local.state_object}.tflock"]
  }

  statement {
    actions   = ["s3:*"]
    resources = [local.site_bucket, "${local.site_bucket}/*"]
  }

  statement {
    actions = [
      "cloudfront:CreateDistribution",
      "cloudfront:CreateOriginAccessControl",
      "cloudfront:UpdateOriginAccessControl",
      "cloudfront:DeleteOriginAccessControl",
    ]
    resources = ["*"]
  }

  statement {
    actions   = ["cloudfront:TagResource"]
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/Project"
      values   = [var.project]
    }
  }

  statement {
    actions = [
      "cloudfront:UpdateDistribution",
      "cloudfront:DeleteDistribution",
      "cloudfront:CreateInvalidation",
      "cloudfront:UntagResource",
    ]
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/Project"
      values   = [var.project]
    }
  }
}

resource "aws_iam_role_policy" "ci" {
  for_each = local.roles

  name = each.key
  role = aws_iam_role.ci[each.key].id
  policy = {
    plan   = data.aws_iam_policy_document.plan.json
    deploy = data.aws_iam_policy_document.deploy.json
  }[each.key]
}

output "role_arns" {
  value = { for name, role in aws_iam_role.ci : name => role.arn }
}
