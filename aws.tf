terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.23"
    }
  }
}

variable "region" {
  type    = string
  default = "us-west-2"
}

variable "image_tag" {
  type    = string
  default = "v1"
}

provider "aws" {
  region = var.region
}

resource "aws_ecr_repository" "blackjack" {
  name         = "blackjack"
  force_delete = true # lets terraform destroy remove pushed images
}

# Lets ECS pull the image and write logs
resource "aws_iam_role" "execution" {
  name = "blackjack-ecs-execution"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "execution" {
  role       = aws_iam_role.execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# Lets ECS create the load balancer and related networking
resource "aws_iam_role" "infrastructure" {
  name = "blackjack-ecs-infrastructure"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ecs.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "infrastructure" {
  role       = aws_iam_role.infrastructure.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSInfrastructureRoleforExpressGatewayServices"
}

resource "aws_ecs_express_gateway_service" "blackjack" {
  service_name            = "midnight-blackjack"
  execution_role_arn      = aws_iam_role.execution.arn
  infrastructure_role_arn = aws_iam_role.infrastructure.arn
  cpu                     = "512"
  memory                  = "1024"
  health_check_path       = "/_stcore/health"
  wait_for_steady_state   = true

  primary_container {
    image          = "${aws_ecr_repository.blackjack.repository_url}:${var.image_tag}"
    container_port = 8501
  }

  # One task only: Streamlit keeps game state in memory
  scaling_target {
    min_task_count            = 1
    max_task_count            = 1
    auto_scaling_metric       = "AVERAGE_CPU"
    auto_scaling_target_value = 60
  }

  depends_on = [
    aws_iam_role_policy_attachment.execution,
    aws_iam_role_policy_attachment.infrastructure,
  ]
}

output "app_url" {
  value = "https://${trimprefix(aws_ecs_express_gateway_service.blackjack.ingress_paths[0].endpoint, "https://")}"
}
