# Deployment

Circle runs on one Intel/AMD EC2 server in `ap-south-1`, with Docker Compose.

| Address | Goes to |
|---|---|
| `https://circle.aryanthakur.tech` | Web app, with `/captions`, `/vault/classify`, `/translate` and `/phone` |
| `https://matrix.circle.aryanthakur.tech` | Synapse |
| `https://rtc.circle.aryanthakur.tech` | Call token service |
| `https://livekit.circle.aryanthakur.tech` | LiveKit |
| ports 7881/tcp and 7882/udp | Call audio and video |

A push to `main` builds the two images on GitHub, then runs `deploy.sh` on the server through AWS Systems Manager. Chat data stays on the server, in `/opt/circle/synapse-data` and Docker volumes. **Terminating the server deletes it.**

## One-time setup

1. **Server:** Ubuntu x86_64 (`m7i-flex.large`, 30 GB) with an Elastic IP, Docker with Compose, `git`, `jq`, `openssl` and the AWS CLI. Clone this repo to `/opt/circle`.
2. **Firewall:** allow 80/tcp, 443/tcp, 7881/tcp and 7882/udp. SSH is not needed.
3. **Server's IAM role:** `AmazonSSMManagedInstanceCore`, plus `ssm:GetParametersByPath` on `/circle/env/`.
4. **GitHub's IAM role:** trusts GitHub's OIDC provider for `repo:rn23thakur@200852898/circle@1511130304:ref:refs/heads/main` only. It may run `AWS-RunShellScript` on this server and read the result.
5. **DNS:** `A` records for `circle`, `matrix.circle`, `rtc.circle` and `livekit.circle`, all pointing to the Elastic IP.
6. **Auth0:** allow the callback URL `https://matrix.circle.aryanthakur.tech/_synapse/client/oidc/callback`, and turn off signups so only the people you add can join.
7. **Settings:** `deploy/push-secrets.sh circle.aryanthakur.tech <elastic-ip>`
8. **GitHub repository settings:** the variable `INSTANCE_ID` and the secret `AWS_ROLE_ARN` (a secret, so the account number stays out of public logs).
9. **Images:** after the first build, make the `circle-web` and `circle-backend` packages public, so the server can pull them without a login.

## Change a secret

Edit your local `.env`, run `deploy/push-secrets.sh` again, then run the **Deploy** workflow from the Actions tab.

## Alerts

CloudWatch alarms (server down, CPU, memory, disk) email through the SNS topic `circle-alerts`, and an AWS Budget emails as credit use grows. Memory and disk use need `deploy/setup-monitoring.sh`, run once on the server, and `cloudwatch:PutMetricData` on its role.
