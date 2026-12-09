resource "aws_launch_template" "pds" {
  name = "pds-launch-template"

  capacity_reservation_specification {
    capacity_reservation_preference = "open"
  }

  cpu_options {
    core_count       = 2
    threads_per_core = 1
  }

  ebs_optimized = true
  instance_type = "t4g.small"

  monitoring {
    enabled = true
  }

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name = "pds-instance"
    }
  }

  user_data = base64encode(templatefile("${path.module}/launch.sh", {
    pds_hostname : var.pds_hostname,
    pds_admin_email : var.pds_admin_email,
  }))
}

resource "aws_key_pair" "my_key_pair" {
  key_name   = var.key_pair_name
  public_key = var.public_key
}

resource "aws_instance" "pds" {
  availability_zone    = var.zone
  key_name             = aws_key_pair.my_key_pair.key_name
  iam_instance_profile = aws_iam_instance_profile.pds_ssm.name
  launch_template {
    version = "$Latest"
    id      = aws_launch_template.pds.id
  }
  instance_type               = "t4g.small"
  subnet_id                   = aws_subnet.pds_subnet.id
  vpc_security_group_ids      = [aws_security_group.pds_sg.id]
  associate_public_ip_address = true
  ami                         = aws_ami.instance_from_snapshot_ami.id

  root_block_device {
    volume_size           = 30
    volume_type           = "gp3"
    delete_on_termination = false
    tags = {
      Name = "pds-root"
    }
  }

  cpu_options {
    core_count       = 2
    threads_per_core = 1
  }

  tags = {
    Name = "pds-instance"
    PDS  = var.pds_hostname
  }

  lifecycle {
    ignore_changes = [
      user_data,
      key_name
    ]
    prevent_destroy = false
  }
}
