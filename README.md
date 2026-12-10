# PDS on EC2

Terraform manages one EC2 instance in `us-west-1b` and a separate encrypted
EBS volume for `/pds`. The data volume is `aws_ebs_volume.pds_data` in
`storage.tf`; Terraform attaches it at `/dev/sdf`. On this Nitro instance,
Linux may give it a different NVMe name. The filesystem UUID, not the NVMe
name, identifies the mount.

The installed PDS stores its databases, blobs, `pds.env`, Caddy configuration,
and Compose file under `/pds`. `pds.env` contains secrets and identity keys.
Do not put it in Git or paste its contents into logs or tickets.

## S3 backup bucket

`s3_backup.tf` creates the private `imdevinc-thf-triggers-backup` S3 bucket.
Run `terraform plan` and review it before applying. The bucket uses
S3-managed encryption, versioning, and HTTPS-only access.
Terraform prevents bucket deletion. No lifecycle rule deletes old versions,
so storage costs grow until you define a retention policy.

The PDS instance role can upload and read backup objects, list the bucket and
its versions, and stop failed multipart uploads. It cannot delete objects.
This bucket does not create backups. The EBS snapshot policy in `backup.tf`
remains separate. Set up a backup job and test restores before relying on
the bucket. Consider cross-region copies or Object Lock if you need
protection from account compromise or accidental deletion.

## Update the AMI without replacing PDS data

**Use EC2's "Replace root volume" action with an AMI.** AWS replaces only the
instance's root volume. It keeps the instance ID, network interfaces, Elastic
IP, and attached non-root EBS volumes. AWS reboots the instance during the
operation. Schedule downtime, even though the action does not require you to
stop the instance.

This is an **AWS operation outside Terraform**. Reconcile Terraform after the
operation, before the next `terraform apply`. Do not change `ami` in
`aws_instance.pds` and immediately apply it: that would plan an instance
replacement instead of a root-volume replacement. The current `launch.sh`
formats `/dev/nvme1n1` and reruns the installer, so **never apply a plan that
replaces `aws_instance.pds` with that script in place**.

### 1. Prepare a suitable AMI

The target AMI must have an ARM64 operating system that boots in this
instance's current boot mode. Check the [AWS AMI requirements][replace-root].
It must also have the software and configuration needed to run this PDS:

- Docker and Compose, the `pds` systemd service, and a working SSM agent.
- A `/pds` mount rule for the **existing data filesystem**, UUID
  `4fa7d43b-2af6-47ec-b7ec-15c98e6c36f0`, plus
  `RequiresMountsFor=/pds` on `pds.service`. Verify the UUID against the
  current volume before each update.
- A guard that prevents PDS, including Docker containers with restart
  policies, from starting against an empty `/pds` directory. Do not run the
  PDS installer on the existing data and do not format the data volume.

An ordinary Ubuntu AMI alone does **not** include this PDS setup. The current
snapshot-based AMI does not become newer when you select it again. Build or
select a prepared, updated AMI, and test its boot and mount behavior away from
production before the cutover. If you create an AMI from an existing instance,
check its block-device mappings: [EC2 can include snapshots of attached data
volumes][create-ami]. Exclude the PDS data volume, and do not bake a stale copy
of `/pds` or `/pds-root-backup` into the root image.

The existing AMI's name says `2025-01-06`, but its backing snapshot was taken
on **2026-01-06**. Check actual AMI and snapshot dates rather than the name.

### 2. Record the current state and back up

Run these commands on your own machine with AWS CLI access. Check the IDs
against AWS before using them; these are the IDs at the time of this guide.

```bash
REGION=us-west-1
INSTANCE_ID=i-07764ec5b805466c1
DATA_VOLUME_ID=vol-0872e9760658ae7b2

terraform plan

aws ec2 describe-instances --region "$REGION" --instance-ids "$INSTANCE_ID" \
  --query 'Reservations[].Instances[].{State:State.Name,AMI:ImageId,BootMode:CurrentInstanceBootMode,Volumes:BlockDeviceMappings[].Ebs.VolumeId}' \
  --output json

aws ec2 describe-volumes --region "$REGION" --volume-ids "$DATA_VOLUME_ID" \
  --query 'Volumes[].{ID:VolumeId,State:State,Attachments:Attachments[].InstanceId,Tags:Tags}' \
  --output json
```

Require a clean Terraform plan **before** the AWS operation. Make a tested,
application-consistent backup of `/pds`, including `pds.env` and the SQLite
databases. The `Snapshot=true` tag selects the data volume for the daily DLM
policy in `backup.tf`, but an EBS snapshot taken during SQLite writes is not
by itself an application-consistent backup. Confirm a recent completed data
snapshot and a restore procedure. Keep a pre-change root snapshot or the old
root volume for rollback. Do not share backup files that contain credentials.

Check the target AMI and record its ID:

```bash
NEW_AMI=ami-REPLACE_ME
aws ec2 describe-images --region "$REGION" --image-ids "$NEW_AMI" \
  --query 'Images[].{ID:ImageId,Name:Name,Architecture:Architecture,BootMode:BootMode,State:State,Root:RootDeviceName}' \
  --output table
```

Stop if the image is not available or is not compatible with the instance.

### 3. Replace only the root volume

Use **EC2 → Instances → select the instance → Actions → Monitor and
troubleshoot → Replace root volume**. Choose **Image**, select the prepared
AMI, and leave **Delete replaced root volume** unchecked. Start the task.
AWS reboots the instance. The data volume remains attached.

Or use the CLI:

```bash
aws ec2 create-replace-root-volume-task --region "$REGION" \
  --instance-id "$INSTANCE_ID" --image-id "$NEW_AMI" \
  --no-delete-replaced-root-volume \
  --query 'ReplaceRootVolumeTask.{ID:ReplaceRootVolumeTaskId,State:TaskState}' \
  --output table
```

Save the `replacevol-...` task ID. Check its state until it is `succeeded`:

```bash
aws ec2 describe-replace-root-volume-tasks --region "$REGION" \
  --replace-root-volume-task-ids replacevol-REPLACE_ME \
  --query 'ReplaceRootVolumeTasks[].{State:TaskState,AMI:ImageId}' \
  --output table
```

If the task fails, consult the [AWS task states and recovery guide][replace-root].
Do not issue a second replacement task without checking whether the instance
has an attached root volume.

### 4. Verify PDS before changing Terraform

Reconnect with SSM and check the data volume and service:

```bash
findmnt /pds -o TARGET,SOURCE,FSTYPE,UUID
sudo test -f /pds/pds.env && echo "PDS data present"
sudo systemctl is-active pds
curl -fsS https://bsky.imdevinc.com/xrpc/_health
```

Confirm that `findmnt` reports the expected UUID, that PDS is healthy, and
that the original data volume is still attached. Check logs if the service
does not start. **Do not run the installer or format a disk as a repair.**
Keep the old root volume and backups until you have verified recovery.
Reverting the OS alone might not reverse application database migrations.

### 5. Reconcile Terraform before the next apply

After the AWS task succeeds, `aws_instance.pds` still points at the old AMI
through `aws_ami.instance_from_snapshot_ami` in `ami.tf`. A subsequent plan
could try to replace the working instance. Update the configuration to point
at the **exact AMI ID used in step 3**, without applying the change before
the AWS operation:

```hcl
# aws.tf, inside aws_instance.pds
ami = var.pds_ami_id

# variables.tf
variable "pds_ami_id" {
  type = string
}
```

Set `pds_ami_id` to the new AMI ID in your ignored `.tfvars` file or another
normal Terraform variable source. The old `aws_ami` resource is now unused.
To keep AWS's old AMI for rollback **without** leaving it in Terraform state,
replace the resource block in `ami.tf` with:

```hcl
removed {
  from = aws_ami.instance_from_snapshot_ami

  lifecycle {
    destroy = false
  }
}
```

Use Terraform 1.7 or newer for `removed` blocks. Run `terraform plan`
and read the entire plan. The expected AMI action is **remove from state
without destroying the AMI**. There must be **no instance or data-volume
replacement**. Root-volume tags may need separate review after AWS creates
the new root volume. Stop and investigate any unexpected action; do not use
`terraform apply` to "fix" a replacement plan.

Only after the plan is safe, apply the Terraform state/configuration change.
Run `terraform plan` again and confirm no unexpected changes. Keep the old
AMI, old root volume, and backups until you have completed recovery checks;
they incur storage costs while retained.

[replace-root]: https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/replace-root.html
[create-ami]: https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/creating-an-ami-ebs.html
