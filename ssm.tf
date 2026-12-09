data "aws_iam_policy_document" "pds_ec2_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "pds_ssm" {
  name               = "pds-ssm"
  assume_role_policy = data.aws_iam_policy_document.pds_ec2_assume_role.json
}

resource "aws_iam_role_policy_attachment" "pds_ssm" {
  role       = aws_iam_role.pds_ssm.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "pds_ssm" {
  name = "pds-ssm"
  role = aws_iam_role.pds_ssm.name
}
