# ShopOps — Blameless Post-Mortem Report

**Date:** December 6, 2026  
**Authors:** Anes Abdelmalek, Nazim Lebiad, Anis Guergouris  
**Environment:** ShopOps AWS Sandbox (`us-east-1`, Account `092942940327`)  
**Severity:** SEV-2 (CI/CD Pipeline Stall & Observability Startup Degradation during Deployment Validation)

---

## 1. Executive Summary
During initial deployment and end-to-end validation of the **ShopOps** e-commerce platform, three infrastructure bottlenecks were encountered and resolved: (1) Jenkins builds stalled and failed Trivy Java vulnerability scanning due to `/tmp` being backed by a 955 MiB `tmpfs` RAM disk on `t3.small`, (2) Grafana experienced `SQLITE_BUSY` startup timeouts under an overly restrictive `256Mi` memory limit, and (3) a simulated `CrashLoopBackOff` pod (`crashloop-test`) plus high worker CPU event validated automated alerting across Prometheus, CloudWatch, SNS, Lambda, DynamoDB, and S3. **Zero customer-facing downtime** occurred on the live Retail Store storefront (`shopops-ui-elb`).

## 2. Incident Timeline (UTC)
| Time (UTC) | Event |
| :--- | :--- |
| **18:19** | Jenkins Build `#1` triggered manually; stalled in `Waiting for next available executor` because built-in node defaulted to `0` executors and Jenkins `TemporarySpaceMonitor` marked the node offline (`950 MiB < 1.00 GiB` free on `/tmp` `tmpfs`). |
| **18:23** | Grafana Pod (`monitoring-grafana`) restarted once after hitting `SQLITE_BUSY` / liveness probe failure during dashboard Bleve indexing under a `256Mi` memory limit. |
| **18:27** | **Mitigation 1 & 2:** Patched Grafana deployment memory limit to `512Mi` (`256Mi` request) -> Pod reached `3/3 Running`. Remounted `/tmp` to `2.0G` and configured `JAVA_OPTS="-Djava.io.tmpdir=/var/lib/jenkins/tmp"` on the 30 GB EBS volume. |
| **18:31** | **Controlled Chaos & Serverless Test:** Deployed `crashloop-test` in `retail` and triggered CloudWatch Alarm `shopops-worker-high-cpu` (`> 75%`). `ShopOpsPodCrashLooping` fired in Prometheus within 30s; SNS invoked `shopops-incident-handler` Lambda, persisting incident `5f7e67a8-02a0-4287-89a0-874bd1b6aea8` to DynamoDB and S3 in `< 2s`. |
| **18:33** | Jenkins Build `#2` (triggered via GitHub Webhook) built `retail-ui:2` cleanly but failed during `trivy image` (`no space left on device` unpacking 965 MiB `trivy-java-db` into `/tmp`). |
| **18:34** | **Mitigation 3:** Updated `Jenkinsfile` to run Trivy with `TMPDIR=/var/lib/jenkins/tmp --cache-dir /var/lib/jenkins/.cache/trivy`. Pushed commit `18e17d3`. |
| **18:38** | GitHub Webhook triggered Build `#3` (`174s`), passing Docker build, Trivy scan, registry push, and rolling out `retail-ui:3` across 5 HPA replicas (`Finished: SUCCESS`). |

## 3. Root Cause Analysis
1. **Ephemeral `tmpfs` Sizing on Amazon Linux 2023 (`t3.small`):** AL2023 mounts `/tmp` as `tmpfs` at 50% of RAM (~955 MiB on 2 GB `t3.small`). Both Jenkins' 1 GB disk threshold and Trivy's 965 MiB Java vulnerability DB exceeded that `tmpfs` budget.
2. **Insufficient Memory Headroom for Grafana 13:** Initial `kube-prometheus-stack` values (`128Mi` request / `256Mi` limit) starved Grafana's concurrent dashboard provisioning and Bleve search indexing.
3. **IAM & Sandbox Guardrails:** AWS Sandbox `VocLabPolicy2` enforces `gp2`/`standard` EBS volumes (`<= 35 GB`), `amazon`-owned AMIs, and denies `eks:CreateCluster`/`ecr:CreateRepository` on `voclabs` — requiring our dual-mode Terraform architecture (`sandbox` vs `eks`) and IMDS `http_put_response_hop_limit = 2` so Kubernetes Pods can assume `LabRole`.

## 4. Action Items & Preventive Controls
| Action Item | Owner | Status |
| :--- | :--- | :--- |
| Configure 2 GB `/tmp` `tmpfs` + `/var/lib/jenkins/tmp` in `jenkins_userdata.sh.tftpl` | Anes Abdelmalek | **Completed** (`1423cfb`) |
| Persist Trivy DB cache & temp files on EBS (`--cache-dir /var/lib/jenkins/.cache/trivy`) | Nazim Lebiad | **Completed** (`18e17d3`) |
| Set Grafana resources to `256Mi` request / `512Mi` limit in `k8s/monitoring-values.yaml` | Anis Guergouris | **Completed** (`1423cfb`) |
| Enforce `http_put_response_hop_limit = 2` on all EC2 instances for Pod DynamoDB IMDS access | ShopOps Team | **Completed** (`54fc7de`) |
| Execute `scripts/cleanup.sh` before closing AWS Lab sessions to prevent credit overrun | ShopOps Team | **Mandatory SOP** |
