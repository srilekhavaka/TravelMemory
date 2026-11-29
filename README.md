# TravelMemory — End-to-End CI/CD Pipeline on AWS (EC2 + ECS Fargate)

## 1. Architecture Overview
TravelMemory is a three-tier MERN application (React/Nginx frontend, Node.js/Express backend, and MongoDB) automated with a two-pipeline Jenkins CI/CD architecture:

* **Source Control (GitHub):** Three-branch strategy (`main` for containerization & local compose, `ci` for continuous integration, `cd` for continuous delivery).
* **CI Pipeline (`ci` branch):** Triggered automatically by a GitHub webhook on push. Runs on an Ubuntu EC2 Jenkins agent (`travelmemory-srilekha`) to execute Gitleaks secret scanning, backend/frontend unit tests, `npm audit`, multi-stage Docker builds, Trivy container vulnerability scanning, and pushes immutable `<BUILD_NUMBER>-<GIT_SHA>` images to Amazon ECR.
* **CD Pipeline (`cd` branch):** Triggered automatically by CI for staging/EC2 rollouts (`DEPLOY_TARGET=ec2`) and manually via parameterized builds for production ECS Fargate rollouts (`DEPLOY_TARGET=ecs` or `both`).
  * **EC2 Staging Target:** Deploys `backend`, `frontend`, `mongo`, and an `nginx` reverse-proxy gateway via Docker Compose over SSH with an Elastic IP.
  * **ECS Fargate Production Target:** Pauses at a manual `Approve production` gate, registers a new ECS Task Definition revision with the new ECR image tag, performs a rolling update behind an Application Load Balancer (`travelmemory-alb`) connected to MongoDB Atlas, runs smoke tests against `/trip` and `/`, and automatically rolls back to the previous task definition revision if any stage fails.

## 2. CI/CD Split: Pros and Cons

| Aspect | Separate `ci` and `cd` Pipelines (Used Here) | Single Monolithic Pipeline |
| :--- | :--- | :--- |
| **Pros** | • **Blast-radius isolation:** CD can re-deploy or roll back an existing ECR image tag in ~2 minutes without rebuilding or re-scanning.<br>• **Least privilege:** Only CD holds SSH keys (`app-pem`) and ECS deployment permissions.<br>• **Flexible promotion:** Same tested image tag promotes from EC2 staging to ECS production behind a manual approval gate. | • Single `Jenkinsfile` to maintain.<br>• No cross-job parameter passing required. |
| **Cons** | • Two `Jenkinsfile`s across two branches (`ci` and `cd`) to keep synchronized.<br>• Requires explicit parameter handoff (`IMAGE_TAG`) between jobs. | • Rollbacks require re-running slow build/test/scan stages.<br>• Production deploy credentials are exposed in the same pipeline that runs untrusted PR/branch builds. |

## 3. Environment Variables & Secrets Table
*(No real values or secrets are stored in Git; sensitive values are injected at runtime via Jenkins Credentials or ECS Task Definitions.)*

| Variable | Where Defined | Purpose |
| :--- | :--- | :--- |
| `AWS_REGION` | `Jenkinsfile` (`ci` & `cd`) | Target AWS region (`ap-south-1`). |
| `ACCOUNT_ID` | `Jenkinsfile` (`ci` & `cd`) | AWS account ID used to construct the ECR registry URI. |
| `REGISTRY` | `Jenkinsfile` (`ci` & `cd`) | Amazon ECR registry endpoint (`<ACCOUNT_ID>.dkr.ecr.<REGION>.amazonaws.com`). |
| `BACKEND_REPO` / `FRONTEND_REPO` | `Jenkinsfile` (`ci` & `cd`) | ECR repository names for backend and frontend images. |
| `IMAGE_TAG` | Generated in CI / Parameter in CD | Immutable tag format `<BUILD_NUMBER>-<SHORT_SHA>` linking CI builds to CD deployments. |
| `APP_IP` | `Jenkinsfile` (`cd`) | Elastic IP of the EC2 staging host (`ubuntu@$APP_IP`). |
| `ALB_DNS` | `Jenkinsfile` (`cd`) | DNS name of the Application Load Balancer fronting ECS Fargate. |
| `AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` | Jenkins Credentials (`aws-srilekha`) | IAM credentials scoped to ECR push/describe and ECS deploy/rollback. |
| `SSH_AUTH_SOCK` (`app-pem-srilekha`) | Jenkins Credentials | SSH private key used by `sshagent` to deploy Docker Compose files to EC2. |
| `PORT` / `NODE_ENV` / `TRUST_PROXY` | `docker-compose.prod.yml` & ECS Task Def | Configures Express port (`3001`), `production` mode, and proxy header trust (`1`). |
| `CORS_ORIGIN` | Generated `.env` (EC2) & ECS Task Def | Restricts API CORS requests to `http://<APP_IP>` on EC2 or `http://<ALB_DNS>` on ECS. |
| `MONGO_URI` | `docker-compose.prod.yml` (EC2) & ECS Task Def | Local `mongodb://mongo:27017/travelmemory` on EC2; MongoDB Atlas URI on ECS Fargate. |

## 4. Sequential vs. Parallel Execution Timings
* **CI Pipeline (`ci` branch):** Executed sequentially (~2–3 minutes total) so fast-fail gates (`Secrets scan` in ~1s, unit tests and `npm audit` in ~25s) stop the pipeline before spending ~60s on Docker image builds, Trivy vulnerability scans, and ECR pushes. Running backend and frontend tests/builds in parallel could save ~20–30s, at the cost of higher CPU/RAM contention on a single build agent.
* **CD Pipeline (`cd` branch):** Executed sequentially (~1–2 minutes for EC2; ~3–5 minutes for ECS after lowering ALB target group deregistration delay from `300s` to `15s`). Deploying `tm-backend` before `tm-frontend` ensures the `/trip` API is healthy behind the ALB before the frontend switches over and runs end-to-end smoke tests.

## 5. Trivy Container Vulnerability Policy
* **CRITICAL CVEs (`--severity CRITICAL --exit-code 1`):** Hard failure gate—blocks pushing vulnerable backend or frontend images to Amazon ECR.
* **HIGH CVEs (`--severity HIGH --exit-code 0 --format table -o trivy-*-high.txt`):** Non-blocking audit—writes full vulnerability tables to `trivy-backend-high.txt` and `trivy-frontend-high.txt`, which are archived on every build via `post { always { archiveArtifacts ... } }` for review without halting delivery.

## 6. Real Failures Hit & How They Were Fixed
1. **Docker Build Exit Code `254` / Missing `package.json` & Base Image Tag Typo:**
   * *Cause:* Initial multi-stage `Dockerfile` referenced an invalid Node tag and lacked an explicit lockfile copy context.
   * *Fix:* Corrected the base image tag to `node:18-alpine`, verified `npm ci` against `package-lock.json`, and validated multi-stage builds locally before pushing to `main`.
2. **ECS `ServiceNotFoundException` & Target Group / Availability Zone Mismatch:**
   * *Cause:* Service name mismatch (`tm-back` vs `tm-backend`), attaching the backend service to `tm-frontend-tg` (port 80) instead of `tm-backend-sg` (port 3001), and ECS placing a Fargate task in an Availability Zone not enabled on `travelmemory-alb`.
   * *Fix:* Enabled all 3 Availability Zones (`ap-south-1a/1b/1c`) on `travelmemory-alb`, lowered target group deregistration delay from `300s` to `15s`, recreated `tm-backend` attached to `tm-backend-sg`, and aligned `Jenkinsfile` service names.
3. **Browser `CORS: origin http://<ALB_DNS> is not allowed` on ECS:**
   * *Cause:* `CORS_ORIGIN` in the `travelmemory-backend` ECS task definition was entered without the `http://` scheme prefix.
   * *Fix:* Registered a new task definition revision (`travelmemory-backend:6`) with `CORS_ORIGIN=http://<ALB_DNS>` and updated `tm-backend` to roll out the new revision.

## 7. Teardown & Resource Cleanup
After capturing all verification screenshots, all lab resources were removed in dependency order:
1. Deleted Jenkins agent node (`travelmemory-srilekha`), CI/CD jobs, credentials (`aws-srilekha`, `app-pem-srilekha`), and project folder (`learners-srilekha`).
2. Deleted the GitHub repository webhook (and any temporary PAT).
3. Terminated EC2 instances (`jenkins-agent-srilekha`, `travelmemory-app-srilekha`), released both Elastic IPs, and deleted custom security groups.
4. Deleted ECS services (`tm-backend`, `tm-frontend`), ECS cluster (`travelmemory-cluster`), Application Load Balancer (`travelmemory-alb`), target groups (`tm-backend-sg`, `tm-frontend-tg`), ECR repositories (`travelmemory-backend`, `travelmemory-frontend`), SSM parameters, and CloudWatch log groups.
5. Deleted IAM role (`travelmemory-app-role-srilekha`), deactivated/deleted IAM access keys, and deleted IAM user (`jenkins-srilekha`).
