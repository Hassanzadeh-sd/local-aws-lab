# Local AWS Lab

Run a full AWS-style lab on your laptop with **Docker + AWS Emulator + Terraform + kind** — test AWS API operations, Infrastructure as Code, and real Kubernetes workloads locally. No AWS account, no cloud bill.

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
- Bash, curl, unzip, dpkg
- ~2 GB free disk
- Docker + kind + kubectl (only for the Kubernetes part)
- **No root required** — the installer falls back to user-local installs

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

# 5. Optional: real Kubernetes with kind
kind create cluster --name cloud-lab
kubectl get nodes
kubectl create deployment hello-local --image=nginx:alpine
```

![kind running a real workload](docs/screenshots/kind-cluster.png)

> **Tip:** if the kind node can't pull images (corporate proxy), pull on the
> host and load it: `docker pull nginx:alpine && kind load docker-image nginx:alpine --name cloud-lab`

## Notes & gotchas (verified)

- **Credentials:** the emulator generates its own credentials on every start
  (`~/.aws/emulator/9297/`) and validates SigV4 signatures — hard-coding fake
  keys (e.g. `access_key = "EMULATOR"`) fails with `403 InvalidAccessKeyId`.
  Always source `scripts/env.sh`.
- **EKS validation is real:** `create-cluster` requires subnets in at least
  two AZs; unknown subnet IDs fail with `InvalidSubnetID.NotFound`. The
  emulator ships pre-seeded subnets `subnet-00000000000000007` …
  `subnet-00000000000000011` across six AZs.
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
