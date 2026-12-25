# An internal load balancer with a fixed address, in front of Traefik. Terraform builds it
# directly, so no load balancer controller has to run in the cluster.

resource "aws_security_group" "nlb" {
  name_prefix = "${var.cluster_name}-ingress-"
  description = "Internal entry point for the apps"
  vpc_id      = data.aws_vpc.this.id
}

resource "aws_vpc_security_group_ingress_rule" "nlb" {
  for_each = {
    for pair in setproduct(keys(local.listeners), var.client_cidrs) :
    "${pair[0]} ${pair[1]}" => { port = local.listeners[pair[0]].port, cidr = pair[1] }
  }

  security_group_id = aws_security_group.nlb.id
  cidr_ipv4         = each.value.cidr
  ip_protocol       = "tcp"
  from_port         = each.value.port
  to_port           = each.value.port
  description       = "Users"
}

resource "aws_vpc_security_group_egress_rule" "nlb" {
  for_each = local.listeners

  security_group_id            = aws_security_group.nlb.id
  referenced_security_group_id = data.aws_eks_cluster.this.vpc_config[0].cluster_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = each.value.node_port
  to_port                      = each.value.node_port
}

resource "aws_vpc_security_group_ingress_rule" "nodes" {
  for_each = local.listeners

  security_group_id            = data.aws_eks_cluster.this.vpc_config[0].cluster_security_group_id
  referenced_security_group_id = aws_security_group.nlb.id
  ip_protocol                  = "tcp"
  from_port                    = each.value.node_port
  to_port                      = each.value.node_port
  description                  = "From the internal load balancer"
}

resource "aws_lb" "ingress" {
  name               = "${var.cluster_name}-ingress"
  internal           = true
  load_balancer_type = "network"
  security_groups    = [aws_security_group.nlb.id]

  subnet_mapping {
    subnet_id            = data.aws_subnet.ingress.id
    private_ipv4_address = var.ingress_ip
  }
}

resource "aws_lb_target_group" "ingress" {
  for_each = local.listeners

  name               = "${var.cluster_name}-${each.value.port}"
  port               = each.value.node_port
  protocol           = "TCP"
  target_type        = "instance"
  vpc_id             = data.aws_vpc.this.id
  preserve_client_ip = true

  # Only the node running Traefik answers, so only it receives traffic.
  health_check {
    protocol            = "TCP"
    interval            = 10
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }
}

resource "aws_lb_listener" "ingress" {
  for_each = local.listeners

  load_balancer_arn = aws_lb.ingress.arn
  port              = each.value.port
  protocol          = "TCP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.ingress[each.key].arn
  }
}

# Replacement nodes are registered automatically.
resource "aws_autoscaling_attachment" "ingress" {
  for_each = local.listeners

  autoscaling_group_name = data.aws_eks_node_group.this.resources[0].autoscaling_groups[0].name
  lb_target_group_arn    = aws_lb_target_group.ingress[each.key].arn
}
