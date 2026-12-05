# Testing post-quantum hybrid TLS on cloud platforms

How you could check X25519MLKEM768 on AWS, Google Cloud, Azure and Cloudflare.

**What was actually done in this lab:** read-only TLS handshakes to public endpoints with
`scripts/check-endpoint.sh` (results in the README and `results/public-endpoints-*.txt`).
I created **no** cloud resources. I ran no `terraform apply`/`plan` and no cloud CLI
commands. Everything about consoles, policies, Terraform and prices below is
**[from docs]** unless marked **[tested here]**.

> Prices and free-tier rules change. Every cost line below is a rough figure from memory
> and public pages around late 2026: **verify before use** on the provider's pricing page.

The test is the same everywhere. Once something is deployed:

```bash
./scripts/check-endpoint.sh your-endpoint.example.com
curl -sv --curves X25519MLKEM768 -o /dev/null https://your-endpoint.example.com/ 2>&1 | grep 'SSL connection'
```

---

## AWS

### Managed service endpoints (nothing to deploy)

AWS says KMS, ACM and Secrets Manager endpoints support ML-KEM hybrid TLS
(AWS Security Blog, "ML-KEM post-quantum TLS now supported in AWS KMS, ACM, and Secrets
Manager"). **[from docs]**

**[tested here]** in eu-central-1 (OpenSSL 3.5.5 client, 2026-12-05):

| Endpoint | X25519MLKEM768 | SecP256r1MLKEM768 | plain X25519 (TLS 1.3) |
|---|---|---|---|
| kms.eu-central-1.amazonaws.com | yes | yes | yes |
| secretsmanager.eu-central-1.amazonaws.com | yes | yes | yes |
| sts.eu-central-1.amazonaws.com | yes | yes | **refused** (close_notify) |
| s3.eu-central-1.amazonaws.com | yes | yes | yes |

The server side being ready is only half of it. Your SDK's TLS stack has to offer the
hybrid group too (see `docs/api-checklist.md`, section 3).

### ALB / NLB

- Security policies with `PQ` in the name offer hybrid key exchange (X25519MLKEM768,
  SecP256r1MLKEM768, SecP384r1MLKEM1024) next to classic ECDHE. **[from docs]**
- AWS recommends `ELBSecurityPolicy-TLS13-1-2-Res-PQ-2025-09` (TLS 1.3 + 1.2) or the FIPS
  variant `ELBSecurityPolicy-TLS13-1-2-Res-FIPS-PQ-2025-09`. Others include
  `ELBSecurityPolicy-TLS13-1-3-PQ-2025-09` (TLS 1.3 only). **[from docs]**
- The console default for new HTTPS/TLS listeners is `ELBSecurityPolicy-TLS13-1-2-Res-PQ-2025-09`,
  but CLI, CloudFormation and CDK still default to `ELBSecurityPolicy-2016-08`. So IaC must
  set the policy explicitly. **[from docs]**
- The PQ policy only covers client to load balancer. The load balancer to target hop is a
  separate TLS connection.

Read-only commands to look at policies (not run here, because they need AWS credentials):

```bash
aws elbv2 describe-ssl-policies --names ELBSecurityPolicy-TLS13-1-2-Res-PQ-2025-09 --region eu-central-1
aws elbv2 describe-listeners --load-balancer-arn <arn> --query 'Listeners[].SslPolicy'
```

Terraform listener: [`snippets/alb-pq-listener.tf`](snippets/alb-pq-listener.tf).
**UNTESTED**: only `terraform fmt -check` was run. Change it through your team's normal
plan/review/CI pipeline.

Minimal test setup: one ALB, one HTTPS listener with a PQ policy, an ACM certificate,
and a fixed-response default action (no targets needed). Then delete it.

**Cost (verify before use):** ALB in eu-central-1 is roughly USD 0.027/hour (about USD 20
per month) plus LCU charges. ACM public certificates are free for use with ELB. A test that
runs for a couple of hours costs cents. AWS accounts created after mid-2025 get a credit-based
free plan (around USD 100 to 200 in credits for a limited period). Older accounts had
750 ALB hours/month in the 12-month free tier.

---

## Google Cloud

- Cloud Load Balancing (Application Load Balancers and proxy Network Load Balancers) supports
  X25519MLKEM768 for client to load balancer connections. **[from docs]**
- It is controlled by the SSL policy's post-quantum key exchange setting (API field
  `postQuantumKeyExchange`, values such as `DEFAULT`, `ENABLED`, `DEFERRED`). Google's docs
  say `DEFAULT` turns it on from **October 2026**, and `DEFERRED` postpones that until
  October 2027. Cached versions of the docs disagree, so check the live
  "Post-quantum TLS" page for Cloud Load Balancing. **[from docs]**
- Check the exact `gcloud compute ssl-policies` flag and Terraform `google_compute_ssl_policy`
  argument names in the current docs. I did not verify them, so no snippet is included.
- **[tested here]** Google's own front ends (`www.google.com`) negotiate X25519MLKEM768 and
  refuse SecP256r1MLKEM768. That tells you about Google's edge, not about your load balancer
  configuration.

**Cost (verify before use):** a global external Application Load Balancer is roughly
USD 0.025/hour for the first forwarding rules (about USD 18 per month) plus data processing.
Google-managed certificates are free. New accounts get a USD 300 trial credit for 90 days.

---

## Azure

### Front Door (Standard / Premium)

- Front Door has a **TLS key exchange policy**, separate from the TLS version policy. Its
  "Standard" policy includes X25519MLKEM768 and is the default for new and existing profiles.
  Hybrid groups need TLS 1.3. If you allow TLS 1.2, keep at least one classical group.
  **[from docs]** (Azure update AZ577668, Nov 2026, and the Front Door "TLS key exchange
  policy" doc)
- The PQ policy covers **client to Front Door only**, not Front Door to origin. **[from docs]**
- **[tested here]** `portal.azure.com` (CNAME to `*.azurefd.net`, so Front Door):
  X25519MLKEM768 yes, SecP256r1MLKEM768 yes, secp256r1 yes, plain X25519 over TLS 1.3
  **refused**.
- **[tested here]** `management.azure.com` (Azure Resource Manager API front end):
  **no PQ**. Hybrid groups and X25519 get a TCP reset (errno 104) with no TLS alert. The
  default OpenSSL client got a HelloRetryRequest and ended on `secp521r1`.
- **[tested here], with a caveat:** `www.microsoft.com` and `azure.microsoft.com` negotiate
  X25519MLKEM768, but from my location both resolve to **Akamai** (`*.edgekey.net`), not
  Front Door. Do not use them as evidence for Azure.

### App Service / Functions

- Microsoft published "Preparing Azure App Service and Azure Functions TLS for post-quantum
  cryptography" (Azure App Service blog, 2026-11-09). Read it for the current status and
  timeline. **[from docs], not verified in detail.**
- Test: deploy a minimal app, then run `check-endpoint.sh <app>.azurewebsites.net` and the
  same against your custom domain. Both are client to front end checks.

**Cost (verify before use):** Front Door Standard has a base fee of roughly USD 35/month plus
requests and data transfer, so delete the profile after testing. App Service Free (F1)
exists, and Basic B1 is roughly USD 13/month. New Azure accounts get about USD 200 credit
for 30 days.

---

## Cloudflare

- PQ hybrid key exchange is **on by default for all plans, including Free**, for visitor to
  Cloudflare edge connections. **[from docs]**
- Cloudflare to origin connections have their own PQ support ("automatic key exchange" for
  origins, per the Cloudflare blog). That only helps if your origin's TLS stack supports
  ML-KEM. **[from docs]**
- **[tested here]** `cloudflare.com` and `hemanthkolli.com` (served by Cloudflare,
  `server: cloudflare`): X25519MLKEM768 yes, SecP256r1MLKEM768 no, classic X25519 and P-256 yes.

**Cost:** Free plan is enough. You need a domain (about USD 10/year) pointed at Cloudflare.

---

## Safety notes for whoever runs these tests

- Use a throwaway account or sandbox project, add budget alerts, and tag everything.
- Deploy through IaC with plan and review. Delete the resources afterwards.
- Probing third-party endpoints: keep it to a few handshakes. That is what
  `scripts/check-public.sh` does (5 openssl handshakes + 1 curl request per host).
