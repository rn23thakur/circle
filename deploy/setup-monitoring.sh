#!/usr/bin/env bash
# Run once on the server, as root: sends memory and disk use to CloudWatch every
# 5 minutes. EC2 reports CPU by itself, but not these two.
set -euo pipefail

cat > /usr/local/bin/circle-metrics <<'SCRIPT'
#!/usr/bin/env bash
set -euo pipefail
token=$(curl -sf -X PUT http://169.254.169.254/latest/api/token -H 'X-aws-ec2-metadata-token-ttl-seconds: 60')
id=$(curl -sf -H "X-aws-ec2-metadata-token: $token" http://169.254.169.254/latest/meta-data/instance-id)
memory=$(awk '/^MemTotal/ {t=$2} /^MemAvailable/ {a=$2} END {printf "%d", (t-a)*100/t}' /proc/meminfo)
disk=$(df --output=pcent / | tail -n 1 | tr -dc 0-9)
put() {
  /usr/local/bin/aws cloudwatch put-metric-data --region ap-south-1 --namespace Circle \
    --metric-name "$1" --unit Percent --value "$2" --dimensions "InstanceId=$id"
}
put MemoryUsed "$memory"
put DiskUsed "$disk"
SCRIPT
chmod 755 /usr/local/bin/circle-metrics

cat > /etc/systemd/system/circle-metrics.service <<'UNIT'
[Unit]
Description=Send memory and disk use to CloudWatch
[Service]
Type=oneshot
ExecStart=/usr/local/bin/circle-metrics
UNIT
cat > /etc/systemd/system/circle-metrics.timer <<'UNIT'
[Unit]
Description=Every 5 minutes
[Timer]
OnBootSec=1min
OnUnitActiveSec=5min
[Install]
WantedBy=timers.target
UNIT
systemctl daemon-reload
systemctl enable --now circle-metrics.timer
systemctl start circle-metrics.service
echo "metrics on"
