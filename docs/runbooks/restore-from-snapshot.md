# Restore from Snapshot

## Overview

Daily EBS snapshots are taken by DLM at 03:00 UTC with 7-day retention.
Use this runbook to restore an instance from snapshot in case of data loss.

## Prerequisites

- Snapshots exist (check `aws ec2 describe-snapshots --filters "Name=tag:SnapshotType,Values=Daily"`)
- Target EC2 instance is stopped or terminated

## Restore Process

### 1. Find the Latest Snapshot

```bash
# List snapshots for a specific instance role (db, cache, app)
INSTANCE_ID=<instance-id>
aws ec2 describe-snapshots \
  --filters "Name=tag:ec2:InstanceId,Values=$INSTANCE_ID" "Name=tag:SnapshotType,Values=Daily" \
  --query "Snapshots[*].[SnapshotId,StartTime]" \
  --output table \
  --no-paginate
```

### 2. Create Volume from Snapshot

```bash
SNAPSHOT_ID=<snapshot-id>
aws ec2 create-volume \
  --snapshot-id $SNAPSHOT_ID \
  --volume-type gp3 \
  --availability-zone ap-southeast-1a \
  --tag-specifications "ResourceType=volume,Tags=[{Key=Name,Value=bounty-restored-volume},{Key=SnapshotRestore,Value=true}]"
```

### 3. Stop & Detach Current Volume

```bash
aws ec2 stop-instances --instance-ids $INSTANCE_ID
aws ec2 wait instance-stopped --instance-ids $INSTANCE_ID

# Get current root volume
OLD_VOLUME=$(aws ec2 describe-instances \
  --instance-ids $INSTANCE_ID \
  --query "Reservations[].Instances[].BlockDeviceMappings[?DeviceName==\`/dev/sda1\`].Ebs.VolumeId" \
  --output text)

aws ec2 detach-volume --volume-id $OLD_VOLUME --instance-id $INSTANCE_ID
```

### 4. Attach Restored Volume

```bash
NEW_VOLUME=<new-volume-id>
aws ec2 attach-volume \
  --volume-id $NEW_VOLUME \
  --instance-id $INSTANCE_ID \
  --device /dev/sda1
```

### 5. Start Instance

```bash
aws ec2 start-instances --instance-ids $INSTANCE_ID
```

### 6. Verify

```bash
aws ssm start-session --target $INSTANCE_ID
# Check data integrity
docker exec bounty-postgres psql -U postgres -c "\l"
```

## Disaster Recovery (Full Replace)

If the instance needs to be recreated entirely:

1. Create a new AMI from the snapshot
2. Launch a new instance from the AMI
3. Update Route 53 records
4. Verify services

```bash
# Create AMI from snapshot
aws ec2 register-image \
  --name "bounty-restored-ami-$(date +%Y%m%d)" \
  --block-device-mappings "DeviceName=/dev/sda1,Ebs={SnapshotId=$SNAPSHOT_ID}" \
  --root-device-name /dev/sda1 \
  --architecture x86_64 \
  --virtualization-type hvm
```
