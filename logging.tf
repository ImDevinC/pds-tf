resource "aws_cloudwatch_log_group" "thf_triggers" {
  name              = "/pds/thf-triggers"
  retention_in_days = 30
}
