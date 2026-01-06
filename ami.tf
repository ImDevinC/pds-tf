resource "aws_ami" "instance_from_snapshot_ami" {
  name                = "pds-ami-from-snapshot-2025-01-06"
  boot_mode           = "uefi"
  virtualization_type = "hvm"
  root_device_name    = "/dev/xvda"
  architecture        = "arm64"
  ena_support         = true

  ebs_block_device {
    device_name           = "/dev/xvda"
    snapshot_id           = "snap-057ff194ba6ea6f2b" # 1/6/2025
    delete_on_termination = false
  }
}
