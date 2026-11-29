terraform {
  required_providers {
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
  }
}

resource "local_file" "order" {
  filename = "${path.module}/order.txt"
  content  = "${var.pizza_order}\n"
}
