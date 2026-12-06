output "lambda_function_name" {
  value = aws_lambda_function.checker.function_name         
}

output "table_name" {
  value = aws_dynamodb_table.check.name
}

output "log_group_name" {
  value = aws_cloudwatch_log_group.pulse_log.name
}

output "schedule_expression" {
  value = var.schedule_expression
}

