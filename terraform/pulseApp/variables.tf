
variable "schedule_expression" {
  description = "This scheduler variable helps set a time period after which the trigger happens"
  type = string
  default = "rate(5 minutes)"
}
