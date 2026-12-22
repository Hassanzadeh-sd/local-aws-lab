# AWS Open Source Emulator Lab

The official AWS Emulator — a local AWS API endpoint — combined with AWS CLI and Terraform: test AWS API operations (S3, DynamoDB, SQS, EKS APIs), practice Infrastructure as Code, and build automation on your laptop or server. No AWS account, no cloud bill.

![Terraform apply against the local emulator](docs/screenshots/terraform-apply.png)

Everything here was tested end-to-end on **aws-emulator v1.0.1348** (Debian 12, x86_64).

## What's inside

| Tool | Role |
|---|---|
| AWS Emulator | Local HTTPS endpoint (`https://127.0.0.1:9297`) simulating AWS APIs: S3, STS, DynamoDB, SQS, EKS, ... |
| AWS CLI v2 | Talks to the emulator with `--endpoint-url` |
| Terraform | Practices IaC against the emulator |

## Requirements

- Linux (Debian/Ubuntu tested), x86_64 or arm64
- Bash, dpkg; `curl` and `unzip` are installed automatically if missing
- ~2 GB free disk
- **No root required**: runs as root, with sudo (asks for your password
  once when system packages are needed), or fully rootless
  (the emulator is extracted into the repo instead of installed via apt)

## Quickstart

```bash
# 1. One-time install (emulator + AWS CLI + Terraform, user-local)
./scripts/install.sh

# 2. Start the emulator in its own terminal (state is in-memory)
aws-emulator

# 3. In another terminal: load the environment and smoke-test
source scripts/env.sh
./scripts/verify.sh

# 4. Optional: Infrastructure as Code against the emulator
cd terraform
terraform init
terraform plan
terraform apply -auto-approve   # creates terraform-local-bucket

# 5. Optional: try more services — DynamoDB and SQS
aws dynamodb create-table --endpoint-url https://127.0.0.1:9297 \
  --table-name Users \
  --attribute-definitions AttributeName=Id,AttributeType=S \
  --key-schema AttributeName=Id,KeyType=HASH \
  --billing-mode PAY_PER_REQUEST
aws dynamodb put-item --endpoint-url https://127.0.0.1:9297 \
  --table-name Users --item '{"Id": {"S": "user-1"}, "Name": {"S": "Sage"}}'
aws sqs create-queue --endpoint-url https://127.0.0.1:9297 --queue-name tasks
aws sqs send-message --endpoint-url https://127.0.0.1:9297 \
  --queue-url https://127.0.0.1:9297/000000000000/tasks --message-body "deploy hello"
aws sqs receive-message --endpoint-url https://127.0.0.1:9297 \
  --queue-url https://127.0.0.1:9297/000000000000/tasks
```

![DynamoDB and SQS against the local emulator](docs/screenshots/dynamodb-sqs.png)

## Install and Test AWS Emulator the Production Way

Fresh-server walkthrough (Debian/Ubuntu, root or passwordless sudo). The
installer handles prerequisites (curl, unzip) automatically:

```bash
# 1. Clone and install (emulator + AWS CLI v2 + Terraform)
git clone https://github.com/Hassanzadeh-sd/local-aws-lab && cd local-aws-lab
./scripts/install.sh

# 2. Run the emulator as a systemd service (auto-restart, survives reboots)
cp deploy/aws-emulator.service /etc/systemd/system/
systemctl daemon-reload && systemctl enable --now aws-emulator

# 3. Load the environment and run the full smoke test
source scripts/env.sh
./scripts/verify.sh
```

`verify.sh` waits up to 15 s for a freshly started emulator, checks
`/__admin/health`, validates the STS identity, and creates/lists/deletes a
test bucket — so you can paste the whole sequence in one go.

Operational notes:

- **Fresh-server waits are visible, not silent:** if `unattended-upgrades`
  is holding the apt lock (common right after first boot), the installer
  shows *which* process holds it (PID + runtime) and a live countdown every
  10 s while it waits — up to 30 minutes before giving up. It then **pauses
  the `unattended-upgrades` service** for the duration of the install so it
  cannot re-grab the lock mid-run, and restarts it automatically when done.
- **Test server in a hurry?** Skip the wait entirely with
  `./scripts/install.sh --force` (or `LAB_FORCE=1 ./scripts/install.sh`):
  it stops `unattended-upgrades`, clears the apt lock, repairs any
  interrupted packages with `dpkg --configure -a`, and installs
  immediately. Killing apt mid-upgrade can leave packages half-configured —
  the repair step handles it — but prefer plain waiting on long-lived machines.
- **Logs & status:** `systemctl status aws-emulator` and `journalctl -u aws-emulator -f`
- **Remote access:** the service deliberately binds to `127.0.0.1:9297`.
  Reach it from your workstation with an SSH tunnel:
  `ssh -L 9297:127.0.0.1:9297 user@your-server` — do **not** expose the
  emulator publicly; it is a dev/test endpoint with generated credentials.
- Emulator state is in-memory — restarting the service resets buckets,
  tables and queues (that is by design for a test endpoint).

## Notes & gotchas (verified)

- **Credentials:** the emulator generates its own credentials on every start
  (`~/.aws/emulator/9297/`) and validates SigV4 signatures — hard-coding fake
  keys (e.g. `access_key = "EMULATOR"`) fails with `403 InvalidAccessKeyId`.
  Always source `scripts/env.sh`.
- **"Unable to locate credentials"** means the emulator isn't running: it
  *generates* the credentials and config files under `~/.aws/emulator/9297/`
  at startup, so exporting those paths before starting it points at files
  that don't exist yet. Start the emulator first (`aws-emulator` or the
  systemd service), then run `source scripts/env.sh`.
- **EKS validation is real:** `create-cluster` requires subnets in at least
  two AZs; unknown subnet IDs fail with `InvalidSubnetID.NotFound`. The
  emulator ships pre-seeded subnets `subnet-00000000000000007` …
  `subnet-00000000000000011` across six AZs.
- **Corporate proxy:** if your shell sets `HTTP(S)_PROXY`, loopback traffic
  must bypass it — `scripts/env.sh` already exports
  `NO_PROXY=127.0.0.1,localhost`.
- **State is in-memory:** buckets, tables and queues vanish when the
  emulator stops (by design for a test endpoint).

## Limitations of the emulator

Development/testing tool, not production: no IAM policy evaluation, partial
service coverage, partial Terraform support, no real Kubernetes behind the
EKS API, no multi-account/multi-Region behavior. Always validate
infrastructure and security behavior against real AWS before deploying.

<!-- TODO: link the published blog walkthrough here -->

## Author

**Sajjad Hassanzadeh (Sage)** — DevOps Specialist

- Website: [hassanzadeh.tech](https://hassanzadeh.tech)
- LinkedIn: [in/hassanzadeh-sd](https://www.linkedin.com/in/hassanzadeh-sd/)
- X: [@hassanzadeh_sd](https://x.com/hassanzadeh_sd)
- GitHub: [@Hassanzadeh-sd](https://github.com/Hassanzadeh-sd)

Questions, feedback, and contributions are welcome — open an issue or connect with me directly.

## License

[MIT](LICENSE)
