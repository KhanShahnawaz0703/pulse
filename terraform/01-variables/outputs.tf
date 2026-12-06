output "order_file" {
  value = local_file.order.filename
}

output "order_text" {
  value = local_file.order.content
}
