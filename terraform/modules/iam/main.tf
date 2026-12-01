#GET CURRENT AWS ACCOUNT ID (used to build predictable ARNs below)

data "aws_caller_identity" "current" {}

#=========================================================================================================================================================================================
#SHARED TRUST POLICY 
#(scoped to a specific github environment name - eg: "dev" or "prod" -
#so a role can only be assumed by a workflow job actually running under
#that exact Github Environment, not just any branch/tag in the repo)

data "aws_iam_policy_document" "assume_role" {

  statement {

    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [var.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${var.github_org}/${var.github_repo}:environment:${var.environment}"]
    }
  }
}

#========================================================================================================================================================================
#1 TERRAFORM EXECUTION ROLE - used by infra.yml
#curated (not administratorAccess) but intentionally broad, since terraform 
#needs to create/modify most services this project touches

resource "aws_iam_role" "terraform" {

  name = "${var.project_name}-${var.environment}-terraform-role"

  assume_role_policy = data.aws_iam_policy_document.assume_role.json
}

data "aws_iam_policy_document" "terraform_permissions" {

  statement {
    sid = "NetworkingAndCompute"
    actions = [
      "ec2:*",
      "eks:*",
      "autoscaling:*",
      "elasticloadbalancing:*"
    ]
    resources = ["*"]
  }

  statement {
    sid = "DataAndStorage"
    actions = [
      "rds:*",
      "s3:*",
      "secretsmanager:*"
    ]
    resources = ["*"]
  }

  statement {
    sid = "EdgeAndDNS"
    actions = [
      "cloudfront:*",
      "acm:*",
      "route53:*"
    ]
    resources = ["*"]
  }

  statement {
    sid       = "ECRManage"
    actions   = ["ecr:*"]
    resources = ["*"]
  }

  statement {
    #Terraform needs to create/attach IAM roles itself - eg the eks
    #cluster role, node role, and IRSA roles for cluster-autoscaler/ALB controller
    sid = "IAMForClusterRoles"
    actions = [
      "iam:CreateRole",
      "iam:DeleteRole",
      "iam:GetRole",
      "iam:GetPolicy",
      "iam:GetPolicyVersion",
      "iam:ListPolicyVersions",
      "iam:ListOpenIDConnectProviders",
      "iam:PassRole",
      "iam:AttachRolePolicy",
      "iam:DetachRolePolicy",
      "iam:PutRolePolicy",
      "iam:DeleteRolePolicy",
      "iam:GetRolePolicy",
      "iam:ListRolePolicies",
      "iam:ListAttachedRolePolicies",
      "iam:TagRole",
      "iam:CreatePolicy",
      "iam:DeletePolicy",
      "iam:CreateOpenIDConnectProvider",
      "iam:GetOpenIDConnectProvider"
    ]
    resources = ["*"]
  }


  statement {
    # Terraform creates and manages the EKS control-plane and application log groups.
    sid = "CloudWatchLogGroupManagement"
    actions = [
      "logs:CreateLogGroup",
      "logs:DeleteLogGroup",
      "logs:DescribeLogGroups",
      "logs:PutRetentionPolicy",
      "logs:DeleteRetentionPolicy",
      "logs:TagResource",
      "logs:UntagResource",
      "logs:ListTagsForResource"
    ]
    resources = ["*"]
  }

  statement {
    #access to read/write the terraform state file itself, for this environment
    sid = "StateBackendAccess"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:ListBucket"
    ]
    resources = [
      "arn:aws:s3:::${var.terraform_state_bucket}",
      "arn:aws:s3:::${var.terraform_state_bucket}/*"
    ]
  }

  statement {
    #access to acquire/release the state lock during apply 
    sid = "StateLockAccess"
    actions = [
      "dynamodb:DescribeTable",
      "dynamodb:GetItem",
      "dynamodb:PutItem",
      "dynamodb:DeleteItem"
    ]
    resources = [
      "arn:aws:dynamodb:${var.aws_region}:${data.aws_caller_identity.current.account_id}:table/${var.terraform_lock_table}"
    ]
  }
}

resource "aws_iam_policy" "terraform" {

  name = "${var.project_name}-${var.environment}-terraform-policy"

  policy = data.aws_iam_policy_document.terraform_permissions.json
}

resource "aws_iam_role_policy_attachment" "terraform" {

  role = aws_iam_role.terraform.name

  policy_arn = aws_iam_policy.terraform.arn
}

#=================================================================================================================================================================================
# PLAN ONLY TRUST POLICY
#(scoped to the repo generally - any ref/branch/tag/PR - deliberately NOT 
#scoped to a Github environment claim like the shared trust policy above.
#Plan is read-only; requiring a prrotected environment for it would force
#every plan to wait on the same required-reviewers approval that's meant
#to gate apply only)

data "aws_iam_policy_document" "assume_role_plan" {

  statement {

    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [var.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values = [
        "repo:${var.github_org}/${var.github_repo}:pull_request",
        "repo:${var.github_org}/${var.github_repo}:ref:refs/heads/*",
        "repo:${var.github_org}/${var.github_repo}:ref:refs/tags/*"
      ]
    }
  }
}

#========================================================================================================================================================================
# TERRAFORM PLAN-ONLY ROLE - used by infra.yml's plan-level-* jobs
# Read-only mirror of the terraform role above: Describe/Get/List actions only,
#across every service any module in this project actually manages.
# No Create/Update/Delete/Attach/PassRole anywhere in this policy.

resource "aws_iam_role" "terraform_plan" {

  name = "${var.project_name}-${var.environment}-terraform-plan-role"

  assume_role_policy = data.aws_iam_policy_document.assume_role_plan.json
}

data "aws_iam_policy_document" "terraform_plan_permissions" {

  statement {
    #read-only mirror of NetworkingAndCompute (vpc module: aws_vpc/
    #aws_subnet/aws_internet_gateway/aws_nat_gateway/aws_eip/route tables;
    #eks module: aws_eks_cluster/aws_eks_node_group)
    sid = "NetworkingAndComputeReadOnly"
    actions = [
      "ec2:Describe*",
      "eks:Describe*",
      "eks:List*",
      "autoscaling:Describe*",
      "elasticloadbalancing:Describe*"
    ]
    resources = ["*"]
  }

  statement {
    #read-only mirror of DataAndStorage (rds module; s3 module's frontend
    #bucket - resources = "*" here for the same reason the original
    #terraform role uses "*": the s3 module appends a random suffix to
    #the bucket name, so the exact ARN isn't knowable statically;
    #secretsmanager module's secret metadata, not its value - see the
    #separate SecretsValueReadOnly statement below for that)
    sid = "DataAndStorageReadOnly"
    actions = [
      "rds:Describe*",
      "rds:ListTagsForResource",
      "s3:GetBucket*",
      "s3:GetObject",
      "s3:ListBucket",
      "s3:GetEncryptionConfiguration",
      "s3:GetLifecycleConfiguration",
      "s3:GetReplicationConfiguration",
      "secretsmanager:DescribeSecret",
      "secretsmanager:ListSecrets",
      "secretsmanager:GetResourcePolicy",
      "secretsmanager:ListSecretVersionIds"
    ]
    resources = ["*"]
  }

  statement {
    #the secrets-manager module manages aws_secretsmanager_secret_version
    #directly, and refreshing that resource during plan needs the actual
    #value (not just metadata) to detect drift - scoped to just this
    #project/environment's secret, same ARN pattern the deployment role
    #already uses, not account-wide
    sid     = "SecretsValueReadOnly"
    actions = ["secretsmanager:GetSecretValue"]
    resources = [
      "arn:aws:secretsmanager:${var.aws_region}:${data.aws_caller_identity.current.account_id}:secret:${var.project_name}/${var.environment}/app-secrets-*"
    ]
  }

  statement {
    #read-only mirror of EdgeAndDNS (acm module's certificate + validation
    #records; cloudfront module's distribution; dns_record module's
    #record; addons module's data "aws_route53_zone" lookup)
    sid = "EdgeAndDNSReadOnly"
    actions = [
      "cloudfront:Get*",
      "cloudfront:List*",
      "acm:Describe*",
      "acm:List*",
      "acm:GetCertificate",
      "route53:Get*",
      "route53:List*"
    ]
    resources = ["*"]
  }

  statement {
    #read-only mirror of ECRManage (ecr module)
    sid = "ECRReadOnly"
    actions = [
      "ecr:Describe*",
      "ecr:List*",
      "ecr:GetRepositoryPolicy",
      "ecr:GetLifecyclePolicy"
    ]
    resources = ["*"]
  }

  statement {
    #read-only mirror of IAMForClusterRoles - no Create/Delete/Attach/
    #PutRolePolicy/PassRole anywhere; plan only ever reads existing roles
    #and policies to detect drift, never mutates or passes them
    sid = "IAMReadOnly"
    actions = [
      "iam:GetRole",
      "iam:GetRolePolicy",
      "iam:ListRolePolicies",
      "iam:ListAttachedRolePolicies",
      "iam:ListRoleTags",
      "iam:GetPolicy",
      "iam:GetPolicyVersion",
      "iam:ListPolicyVersions",
      "iam:GetOpenIDConnectProvider",
      "iam:ListOpenIDConnectProviders"
    ]
    resources = ["*"]
  }

  statement {
    #read the state file only - no PutObject, since plan never writes
    #a new state file (that only happens on apply)
    sid = "StateBackendReadOnly"
    actions = [
      "s3:GetObject",
      "s3:ListBucket"
    ]
    resources = [
      "arn:aws:s3:::${var.terraform_state_bucket}",
      "arn:aws:s3:::${var.terraform_state_bucket}/*"
    ]
  }

  statement {
    #NOT read-only, and deliberately kept: Terraform's S3 backend still
    #acquires a real DynamoDB lock during `init`/`plan`, even though the
    #operation against actual AWS resources is entirely read-only. This
    #is a backend-locking requirement, not scope creep.
    sid = "StateLockAccess"
    actions = [
      "dynamodb:DescribeTable",
      "dynamodb:GetItem",
      "dynamodb:PutItem",
      "dynamodb:DeleteItem"
    ]
    resources = [
      "arn:aws:dynamodb:${var.aws_region}:${data.aws_caller_identity.current.account_id}:table/${var.terraform_lock_table}"
    ]
  }
}

resource "aws_iam_policy" "terraform_plan" {

  name = "${var.project_name}-${var.environment}-terraform-plan-policy"

  policy = data.aws_iam_policy_document.terraform_plan_permissions.json
}

resource "aws_iam_role_policy_attachment" "terraform_plan" {

  role = aws_iam_role.terraform_plan.name

  policy_arn = aws_iam_policy.terraform_plan.arn
}


#=================================================================================================================================================
#DEPLOYMENT ROLE - used by backend.yml
#Narrow: only push to THIS environment's ECR repos, describe THIS environment's 
#EKS cluster, and read THIS environment's one Secrets Manager secret 

resource "aws_iam_role" "deployment" {

  name = "${var.project_name}-${var.environment}-deployment-role"

  assume_role_policy = data.aws_iam_policy_document.assume_role.json
}

data "aws_iam_policy_document" "deployment_permissions" {

  statement {
    #this specific action does not support resource-level scoping in IAM
    sid       = "ECRAuth"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid = "ECRPush"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:CompleteLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:InitiateLayerUpload",
      "ecr:PutImage",
      "ecr:BatchGetImage"
    ]
    resources = [
      for repo in var.ecr_repositories :
      "arn:aws:ecr:${var.aws_region}:${data.aws_caller_identity.current.account_id}:repository/${var.project_name}/${var.environment}/${repo}"
    ]
  }

  statement {
    sid     = "EKSDescribeOnly"
    actions = ["eks:DescribeCluster"]
    resources = [
      "arn:aws:eks:${var.aws_region}:${data.aws_caller_identity.current.account_id}:cluster/${var.cluster_name}"
    ]
  }
}

resource "aws_iam_policy" "deployment" {

  name = "${var.project_name}-${var.environment}-deployment-policy"

  policy = data.aws_iam_policy_document.deployment_permissions.json
}

resource "aws_iam_role_policy_attachment" "deployment" {

  role = aws_iam_role.deployment.name

  policy_arn = aws_iam_policy.deployment.arn
}


# EKS ACCESS ENTRY (kubernetes RBAC mapping for the deployment role.)
#
# IAM alone only gets us authenticated to the cluster - it says nothing about what you're
# authorised to do once connected. Kubernetes RBAC is a separate layer,
# and eks access entries are the modern, aws-recommended way to map an 
# IAM principal to that RBAC layer.  Without this, `helm upgrade`/`kubectl` calls using
# this role's kubeconfig would fail with "Unauthorized" against the
# Kubernetes API, regardless of how correct the IAM policy above is.

resource "aws_eks_access_entry" "deployment" {

  cluster_name = var.cluster_name

  principal_arn = aws_iam_role.deployment.arn

  type = "STANDARD"

  kubernetes_groups = [
    "vauras-backend-deployer"
  ]
}


#=================================================================================================================================================================
# TERRAFORM APPLY ROLE - EKS ACCESS
#
# The Terraform execution role is used by infra.yml's apply job.
#
# Terraform itself manages cluster-level Kubernetes resources such as:
#   - namespaces
#   - Helm releases
#   - ClusterSecretStore
#   - AWS Load Balancer Controller
#   - ExternalDNS
#   - Metrics Server
#   - Cluster Autoscaler
#
# Therefore this role needs cluster-wide Kubernetes administrative access.
#
# This is separate from the AWS IAM permissions above:
#
#   AWS IAM policy
#       -> allows the role to call AWS APIs
#
#   EKS access entry + access policy
#       -> allows the authenticated IAM role to act through
#          the Kubernetes API
#=================================================================================================================================================================

resource "aws_eks_access_entry" "terraform" {

  cluster_name = var.cluster_name

  principal_arn = aws_iam_role.terraform.arn

  type = "STANDARD"
}

resource "aws_eks_access_policy_association" "terraform_cluster_admin" {

  cluster_name = var.cluster_name

  principal_arn = aws_iam_role.terraform.arn

  policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

  access_scope {
    type = "cluster"
  }

  depends_on = [
    aws_eks_access_entry.terraform
  ]
}


#=============================================================================================================================================================================
# TERRAFORM PLAN ROLE - EKS ACCESS 
#
# The plan role must be able to inspect Kubernetes resources so that
# Terraform/Helm providers can refresh their state during `terraform plan` .
#
# It receives read-only EKS access and cannot create/update/delete
# Kubernetes resources.
# ====================================================================================================================================================================================

resource "aws_eks_access_entry" "terraform_plan" {

  cluster_name = var.cluster_name

  principal_arn = aws_iam_role.terraform_plan.arn

  type = "STANDARD"
}

resource "aws_eks_access_policy_association" "terraform_plan_view" {

  cluster_name = var.cluster_name

  principal_arn = aws_iam_role.terraform_plan.arn

  policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSViewPolicy"

  access_scope {
    type = "cluster"
  }

  depends_on = [
    aws_eks_access_entry.terraform_plan
  ]
}

# AmazonEKSViewPolicy intentionally excludes Kubernetes Secrets. Terraform's
# Kubernetes provider must read existing Secrets (for example the Grafana
# admin Secret) during refresh/plan, so grant the plan role the separate,
# read-only SecretReader policy as well.
resource "aws_eks_access_policy_association" "terraform_plan_secret_reader" {
  cluster_name  = var.cluster_name
  principal_arn = aws_iam_role.terraform_plan.arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSSecretReaderPolicy"

  access_scope {
    type = "namespace"
    namespaces = [
      "kube-system",
      "observability"
    ]
  }

  depends_on = [aws_eks_access_entry.terraform_plan]
}

#=================================================================================================================================================================
#FRONTEND ROLE - used by frontend.yml
#Narrow: Only sync THIS environment's frontend bucket, Invalidate Cloudfront.

resource "aws_iam_role" "frontend" {

  name = "${var.project_name}-${var.environment}-frontend-role"

  assume_role_policy = data.aws_iam_policy_document.assume_role.json
}



data "aws_iam_policy_document" "frontend_permissions" {

  # ================================================================
  # LIST THE BUCKET
  #
  # ListBucket works on the bucket ARN itself, not bucket/*.
  #
  # The prefix condition means the deployment role can only list:
  #
  #   releases/
  #   current/
  #
  # It cannot use ListBucket to inspect arbitrary prefixes.
  # ================================================================

  statement {
    sid = "S3ListFrontendPrefixes"

    actions = [
      "s3:ListBucket"
    ]

    resources = [
      "arn:aws:s3:::${var.bucket_name}-${var.environment}-frontend-*"
    ]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"

      values = [
        "releases",
        "releases/*",
        "current",
        "current/*"
      ]
    }
  }


  # ================================================================
  # UPLOAD IMMUTABLE RELEASE
  #
  # GitHub Actions creates:
  #
  #   releases/<commit-sha>/...
  #
  # The role can CREATE release objects.
  #
  # IMPORTANT:
  # There is deliberately NO s3:DeleteObject permission here.
  #
  # Once a release exists, this role cannot delete it.
  # ================================================================

  statement {
    sid = "S3UploadFrontendReleases"

    actions = [
      "s3:PutObject"
    ]

    resources = [
      "arn:aws:s3:::${var.bucket_name}-${var.environment}-frontend-*/releases/*"
    ]
  }


  # ================================================================
  # READ IMMUTABLE RELEASES
  #
  # Needed when we promote:
  #
  #   releases/<sha>/
  #
  # into:
  #
  #   current/
  #
  # S3 must be able to read the release objects through the
  # deployment command.
  # ================================================================

  statement {
    sid = "S3ReadFrontendReleases"

    actions = [
      "s3:GetObject"
    ]

    resources = [
      "arn:aws:s3:::${var.bucket_name}-${var.environment}-frontend-*/releases/*"
    ]
  }


  # ================================================================
  # PROMOTE RELEASE INTO CURRENT
  #
  # current/ is the mutable deployment location.
  #
  # The deployment role may:
  #
  #   PUT objects into current/
  #   DELETE objects from current/
  #
  # We keep this separate from releases/.
  # ================================================================

  statement {
    sid = "S3PromoteFrontendRelease"

    actions = [
      "s3:PutObject",
      "s3:DeleteObject",
      "s3:GetObject"
    ]

    resources = [
      "arn:aws:s3:::${var.bucket_name}-${var.environment}-frontend-*/current/*"
    ]
  }


  # ================================================================
  # CLOUDFRONT
  #
  # The role only needs permission to create invalidations.
  # It cannot modify the distribution configuration.
  # ================================================================

  statement {
    sid = "CloudFrontInvalidateOnly"

    actions = [
      "cloudfront:CreateInvalidation"
    ]

    resources = [
      "*"
    ]
  }
}

resource "aws_iam_policy" "frontend" {

  name = "${var.project_name}-${var.environment}-frontend-policy"

  policy = data.aws_iam_policy_document.frontend_permissions.json
}

resource "aws_iam_role_policy_attachment" "frontend" {

  role = aws_iam_role.frontend.name

  policy_arn = aws_iam_policy.frontend.arn
}