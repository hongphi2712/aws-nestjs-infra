variable "min_password_length" {
  type    = number
  default = 16
}
variable "require_lowercase" {
  type    = bool
  default = true
}
variable "require_uppercase" {
  type    = bool
  default = true
}
variable "require_numbers" {
  type    = bool
  default = true
}
variable "require_symbols" {
  type    = bool
  default = true
}
variable "max_password_age_days" {
  type    = number
  default = 90
}
variable "password_reuse_prevention" {
  type    = number
  default = 5
}
variable "allow_users_to_change_password" {
  type    = bool
  default = true
}
variable "hard_expiry" {
  type    = bool
  default = false
}

resource "aws_iam_account_password_policy" "main" {
  minimum_password_length        = var.min_password_length
  require_lowercase_characters   = var.require_lowercase
  require_uppercase_characters   = var.require_uppercase
  require_numbers                = var.require_numbers
  require_symbols                = var.require_symbols
  max_password_age               = var.max_password_age_days
  password_reuse_prevention      = var.password_reuse_prevention
  allow_users_to_change_password = var.allow_users_to_change_password
  hard_expiry                    = var.hard_expiry
}
