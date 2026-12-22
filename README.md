# AWS Open Source Emulator Lab

The official AWS Emulator — a local AWS API endpoint — combined with Terraform and kind: test AWS API operations, Infrastructure as Code, and real Kubernetes workloads on your laptop or server. No AWS account, no cloud bill.

![Terraform apply against the local emulator](docs/screenshots/terraform-apply.png)

Everything here was tested end-to-end on **aws-emulator v1.0.1296** (Debian 12, x86_64).

## What's inside

| Tool | Role |
|---|---|
| AWS Emulator | Local HTTPS endpoint (`https://127.0.0.1:9297`) simulating AWS APIs: S3, STS, EKS, DynamoDB, SQS, ... |
| AWS CLI v2 | Talks to the emulator with `--endpoint-url` |
| Terraform | Practices IaC against the emulator |
| kind | Real Kubernetes in Docker for actual workloads (the emulator's EKS is API simulation only) |

## Requirements

- Linux (Debian/Ubuntu tested), x86_64 or arm64
- Bash, dpkg; `curl` and `unzip` are installed automatically if missing
- ~2 GB free disk
- Docker + the `kind`/`kubectl` binaries, only for the Kubernetes part —
  the optional `scripts/install-k8s-tools.sh` installs those binaries;
  Docker itself is a system package (`apt-get install docker.io` on a test box)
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

# 5. Optional: real Kubernetes with kind (Docker required)
./scripts/install-k8s-tools.sh    # one-time: installs kind + kubectl
kind create cluster --name cloud-lab
kubectl get nodes
kubectl create deployment hello-local --image=nginx:alpine
```

![kind running a real workload](docs/screenshots/kind-cluster.png)

> **Tip:** if the kind node can't pull images (corporate proxy), pull on the
> host and load it: `docker pull nginx:alpine && kind load docker-image nginx:alpine --name cloud-lab`

> **Tip:** clone from your home directory (or any folder that isn't itself a
> copy of the repo). Cloning while *inside* an existing `local-aws-lab`
> folder creates a nested `local-aws-lab/local-aws-lab` — harmless but
> confusing. If that happened: `mv local-aws-lab/local-aws-lab ~/local-aws-lab-fixed && cd ~/local-aws-lab-fixed`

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
- **Cloned before 2026-12-21?** If `./scripts/install.sh` says
  *Permission denied*, run `git pull` (scripts are now executable) or
  `bash scripts/install.sh`.
- Emulator state is in-memory — restarting the service resets buckets and
  clusters (that is by design for a test endpoint).

## Notes & gotchas (verified)

- **Credentials:** the emulator generates its own credentials on every start
  (`~/.aws/emulator/9297/`) and validates SigV4 signatures — hard-coding fake
  keys (e.g. `access_key = "EMULATOR"`) fails with `403 InvalidAccessKeyId`.
  Always source `scripts/env.sh`.
- **EKS validation is real:** `create-cluster` requires subnets in at least
  two AZs; unknown subnet IDs fail with `InvalidSubnetID.NotFound`. The
  emulator ships pre-seeded subnets `subnet-00000000000000007` …
  `subnet-00000000000000011` across six AZs.
- **"Unable to locate credentials"** means the emulator isn't running: it
  *generates* the credentials and config files under `~/.aws/emulator/9297/`
  at startup, so exporting those paths before starting it points at files
  that don't exist yet. Start the emulator first (`aws-emulator` or the
  systemd service), then run `source scripts/env.sh`.
- **Corporate proxy:** if your shell sets `HTTP(S)_PROXY`, loopback traffic
  must bypass it — `scripts/env.sh` already exports
  `NO_PROXY=127.0.0.1,localhost`.
- **State is in-memory:** buckets/clusters vanish when the emulator stops.
  The kind cluster is a real Docker container and survives until
  `kind delete cluster --name cloud-lab`.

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
