#!/usr/bin/env bash
set -euo pipefail
umask 077

db=/pds/thf-triggers/data/triggers.db
bucket=imdevinc-thf-triggers-backup
mkdir -p -m 0700 /var/backups/thf-triggers

workdir=$(mktemp -d /var/backups/thf-triggers/backup.XXXXXXXX)
backup="$workdir/triggers.db"
trap 'rm -f "$backup"; rmdir "$workdir"' EXIT

sqlite3 -bail "$db" ".backup '$backup'"
test "$(sqlite3 -bail "$backup" 'PRAGMA integrity_check;')" = ok

name="triggers-$(date -u +%Y%m%dT%H%M%SZ)-$(basename "$workdir").db"
/usr/local/bin/aws s3 cp "$backup" "s3://$bucket/thf-triggers/$name" \
  --only-show-errors
