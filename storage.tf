resource "aws_ebs_volume" "pds_data" {
  availability_zone = var.zone
  size              = 30
  type              = "gp3"
  encrypted         = true

  tags = {
    Name     = "pds-data"
    Snapshot = "true"
  }

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_volume_attachment" "pds_data" {
  device_name = "/dev/sdf"
  volume_id   = aws_ebs_volume.pds_data.id
  instance_id = aws_instance.pds.id
}
