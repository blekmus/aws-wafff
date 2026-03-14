# WAFFF

![dashboard](https://media.dinil.dev/6DP5R7R48G8U.png)

![aws](https://media.dinil.dev/7Vo0hWUONFB0.png)

This is a serverless, automated Web Application Firewall management dashboard for AWS. It allows you to manually block and unblock IP CIDR ranges or specific IPs. It automates the ingestion of known malicious IPs using threat intelligence data from AbuseIPDB. When a malicious IP accesses the resource an email is sent out using `SNS`. The firewall ACL created by this can be attached to any other service running on the same AWS account.

The entire stack is deployed using Terraform. Of course this isn't practical, so just think of it as a Proof-of-Concept.

![WAF Dashboard](https://img.shields.io/badge/AWS-Serverless-orange?style=for-the-badge&logo=amazon-aws)
![Terraform](https://img.shields.io/badge/Infrastructure-Terraform-blueviolet?style=for-the-badge&logo=terraform)
![React](https://img.shields.io/badge/Frontend-React-61DAFB?style=for-the-badge&logo=react)

## Architecture

```text
      Manual Action (Browser)            Malicious IPs (AbuseIPDB)
                │                                   │
                ▼                                   ▼
      Frontend (S3 + CloudFront)         EventBridge Scheduler (6h)
                │                                   │
                ▼                                   ▼
      API Gateway (HTTP)                 Lambda: abuseipdb-ingest
                │                                   │
      ┌─────────┴─────────┐                         │
      ▼                   ▼                         │
Lambda: add-ip     Lambda: remove-ip                │
      │                   │                         │
      └─────────┬─────────┘                         │
                ▼                                   │
        AWS WAF IP Set <────────────────────────────┘
                │
                ▼
        DynamoDB (Audit Log)
```

| Layer              | Technology                                |
| :----------------- | :---------------------------------------- |
| **Infrastructure** | Terraform                                 |
| **Compute**        | AWS Lambda                                |
| **Storage**        | DynamoDB, S3, SSM Parameter Store         |
| **API**            | API Gateway v2 (HTTP API)                 |
| **Frontend**       | React & Tailwind on S3 through CloudFront |
| **Security**       | AWS WAF v2, AbuseIPDB integration         |
| **Observability**  | CloudWatch Dashboards & Alarms, SNS       |

## Deployment

### Prerequisites

- Terraform ≥ 1.0
- AWS CLI configured with credentials
- AbuseIPDB API Key (optional, for automated IP collection)
- Sufficient IAM permissions (WAFv2, Lambda, API Gateway, S3, CloudFront, DynamoDB, SNS)

### One-command deploy

```bash
chmod +x deploy.sh
./deploy.sh
```

This script will:

1. `terraform fmt` → `terraform init` → `terraform validate`.
2. `terraform apply -auto-approve` to provision all resources.
3. Inject the live API Gateway URL into the frontend.
4. Sync the `frontend/` directory to the S3 hosting bucket

Afterwards, get key from AbuseIPDB and run the following command to save it in SSM. Set email for a notification when there's a malicious request.

```bash
aws ssm put-parameter \
  --name "/${var.project_name}/abuseipdb-key" \
  --value "YOUR_API_KEY" \
  --type "SecureString"

aws ssm put-parameter \
  --name "/${var.project_name}/alert-email" \
  --value "YOUR_EMAIL" \
  --type "String"
```

### Destroy

```sh
<!-- delete ACLs, Lambdas, Database etc. -->
cd terraform && terraform plan -destroy

<!-- delete s3 buckets -->
aws s3 ls s3://$(cd terraform && terraform output -raw frontend_bucket) --recursive
```

## Notes

- Terraform state: terraform.tfstate is local and not on the cloud. This isn't some widely used application, so why not keep it local?
- CORS: API Gateway is currently configured with allow_origins = ["*"]. If I were hosting this for reals, I would tighten it.

Because everything is decoupled, expanding this is pretty straightforward.

- **Geo-Blocking**: I could create another `aws_wafv2_rule_group` and have that block whole countries, and maybe even make a UI of the world map and have the user select which countries to allow/disallow from.
- **Frontend Authentication**: Just need to attach an `Amazon Cognito` user pool Authorizer to the API Gateway integration and bam, authentication.
- **Rate Limiting**: Not sure as of yet how to do this but seems doable enough.
