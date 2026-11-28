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
  content  = "3 medium veggie pizzas\n"
}
