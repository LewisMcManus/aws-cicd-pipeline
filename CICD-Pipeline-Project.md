# AWS CI/CD Pipeline

## Overview

A fully automated CI/CD pipeline on AWS for deploying a web application across a secure, scalable, highly available environment.

A push to GitHub triggers AWS CodePipeline, which runs CodeBuild for build and automated testing, then CodeDeploy for deployment across an Auto Scaling Group of EC2 instances provisioned via CloudFormation. An Application Load Balancer distributes traffic over HTTPS, mapped to a custom domain via Route 53. CloudWatch and CloudTrail provide monitoring and audit logging, and security groups restrict inbound access to HTTPS only, with direct instance access blocked.

> *![Architecture Diagram](screenshots/AWS-CICD-Architecture.drawio.png)*

---

## Architecture

### High-Level Flow

- Developer pushes code from a development EC2 instance to GitHub
- The push triggers CodePipeline automatically
- CodeBuild compiles the code and runs automated tests
- CodeDeploy deploys successful builds to all healthy EC2 instances tagged `webserver`
- An Application Load Balancer (ALB) distributes traffic across the Auto Scaling Group, routing only to instances that pass health checks
- Route 53 resolves the custom domain to the ALB over HTTPS

### Core Components

| Component | Role |
|---|---|
| **CodePipeline** | Orchestrates build → test → deploy on every push |
| **CodeBuild** | Compiles the application and runs automated tests |
| **CodeDeploy** | Deploys successful builds to EC2 instances |
| **EC2 + Auto Scaling Group** | Hosts the application; replaces unhealthy instances automatically |
| **Application Load Balancer** | Distributes traffic, terminates SSL/TLS, routes only to healthy targets |
| **Route 53** | DNS, resolves the custom domain to the ALB |
| **CloudFormation** | Provisions the EC2/Auto Scaling infrastructure |
| **ACM** | Issues and manages the SSL/TLS certificate used by the ALB |
| **CloudWatch / CloudTrail** | Metrics, alerting, and API audit logging |

**Application deployed:** a small JSP-based system dashboard ("CloudOps") that reports its own instance hostname, private IP, request count, and timestamp — built specifically to make load balancing across the Auto Scaling Group visible, since two consecutive requests hitting different instances (see Screenshots) is direct proof the ALB is distributing traffic rather than pinning to one host.

---

## IAM Roles

- **CodePipeline** — permissions to retrieve source from GitHub, read/write pipeline artifacts in S3 (`s3:Get*`), and invoke CodeBuild and CodeDeploy.
- **CodeBuild** — retrieves source artifacts from S3, executes the build, and writes logs to CloudWatch (`logs:PutLogEvents`).
- **CodeDeploy** — creates and manages deployments (`codedeploy:CreateDeployment`), retrieves deployment status, and interacts with the target EC2 instances.
- **EC2 instances** (Auto Scaling Group) — access to S3, ability to communicate with CodeDeploy, and permission to send logs/metrics to CloudWatch.

**Security practices:** all roles use temporary credentials via IAM, no hardcoded access keys anywhere in the pipeline. Permissions are scoped to the specific actions each role needs, following least privilege.

---

## Technologies Used

- **AWS CodePipeline** — orchestrates the CI/CD workflow
- **AWS CodeBuild** — build and automated testing
- **AWS CodeDeploy** — automated deployment to EC2
- **Amazon EC2 + Auto Scaling Group** — application hosting, high availability
- **AWS CloudFormation** — infrastructure as code
- **Application Load Balancer** — traffic distribution, health checks, SSL/TLS termination
- **Amazon Route 53** — DNS and domain routing
- **AWS Certificate Manager** — SSL/TLS certificate management
- **Amazon CloudWatch** — monitoring, metrics, alerting
- **AWS CloudTrail** — API activity logging
- **Amazon S3** — artifact and log storage
- **GitHub** — source repository, pipeline trigger
- **Linux (EC2)** — instance operating system

---

## CI/CD Pipeline Workflow

1. **Code commit** — code is pushed from the development instance to GitHub, triggering the pipeline.
2. **CodePipeline** — detects the change and starts execution automatically.
3. **CodeBuild** — retrieves the source artifact from S3, compiles the application, and runs automated tests. Only successful builds proceed.
4. **CodeDeploy** — deploys the build to every healthy EC2 instance tagged `webserver`, ensuring consistency across the fleet.
5. **Application hosting** — the ALB distributes incoming traffic evenly across the Auto Scaling Group, routing only to instances passing health checks.

---

## Infrastructure Setup

### EC2 Instances
- A development instance, linked to GitHub for push/pull operations
- Two identical deployment instances, provisioned via CloudFormation and managed by an Auto Scaling Group for high availability and fault tolerance

### Load Balancer
- Distributes traffic evenly across healthy target group instances
- Terminates SSL/TLS at the ALB and redirects HTTP → HTTPS
- Performs health checks against the target group

### Security Groups and HTTPS
- SSL/TLS certificate issued via AWS Certificate Manager, attached to the ALB
- Security groups configured so that:
  - SSH (port 22) to the development instance is restricted to a specific authorised IP, not open to `0.0.0.0/0`
  - The ALB accepts inbound HTTPS (port 443) only
  - **The EC2 instances' security group only accepts inbound traffic from the ALB's security group** — this is the mechanism that actually prevents direct internet access to the instances (the original description of "blocking access via public DNS" isn't quite how this works technically; it's the security group rule restricting the *source*, not something about the DNS name itself)

### Domain Configuration
- Domain managed via Route 53, with a hosted zone pointing DNS records at the ALB
- A custom domain was purchased specifically for this project

---

## Monitoring and Logging

- **CloudWatch** — monitors system health and performance; sends email alerts when configured thresholds are breached
- **CloudTrail** — logs API activity and security events, stored in S3

**Worth adding for completeness:** the specific metrics and thresholds being alerted on (e.g. CPU utilisation, unhealthy host count, 5xx error rate) — "sends alerts when thresholds are reached" doesn't tell a reviewer what's actually being watched or why those particular signals were chosen.

---

## Cost Considerations

Worth being explicit about, especially if this was built using free credits: an ALB, two continuously-running EC2 instances, and a registered custom domain are **not free-tier resources** — an ALB alone typically costs more per month than a single small EC2 instance. If this pipeline isn't actively being demoed or developed, consider:

- Scaling the Auto Scaling Group down to zero, or terminating the instances, when not in active use
- Deleting the ALB when not needed (it can be recreated via CloudFormation each time, which is also a good argument for keeping infrastructure-as-code up to date)
- Being aware the custom domain registration is a recurring annual cost independent of AWS usage — decide whether to keep or let it lapse once the project is no longer being actively shown

---

## Challenges & Solutions

**ALB health checks failing.** The target group's health check path pointed at the wrong location. Correcting the path resolved it, and all instances registered healthy.

**Maintaining security.** Security groups restrict traffic to port 443/HTTPS only, with HTTP redirected to HTTPS. Direct access to EC2 instances via public DNS is blocked (instances only accept traffic from the ALB's security group, not the public internet). SSH is restricted to a specific IP rather than open. Pipeline artifacts are stored securely in S3.

**Pipeline failures.** Build and deploy specs (`buildspec.yml`/`appspec.yml`) had configuration errors; correcting them resolved the failures. A rollback step was also added so a failed deployment automatically reverts to the last successful release.

**Load balancer not routing evenly.** Traffic was consistently hitting the same instance on refresh. Cause was target group *stickiness* being enabled; disabling it restored an even 50/50 split across instances.

---

## Future Improvements

**Containerisation with Docker.** Packaging the application and its dependencies into a container image would guarantee a consistent runtime across all instances, simplify deployments, and let new Auto Scaling Group instances pull and run the same image rather than deploying raw code.

**Kubernetes (Amazon EKS).** Moving from EC2-based deployment to containerised workloads running as pods would improve resilience (automatic container restarts) and allow scaling at the container level rather than relying solely on instance-level Auto Scaling. CodeBuild could build images and push them to the cluster, keeping most of the existing pipeline structure.

**Infrastructure as Code via Terraform.** Managing EC2, the ALB, Auto Scaling Group, and related resources through Terraform would improve consistency, enable environment replication, and allow fast, repeatable rebuilds in the event of a security incident or environment loss.

**Deeper pipeline observability.** Explicit CloudWatch alarms and dashboards for deployment success rate, rollback frequency, and build duration would give more concrete evidence of pipeline reliability over time, beyond the qualitative account in Challenges & Solutions.

---

## Screenshots

> *![Architecture Diagram](screenshots/AWS-CICD-Architecture.drawio.png)*

> *![EC2 instances](screenshots/instances.png)*

> *![Application Load Balancer](screenshots/alb.png)*

> *![ALB target group health](screenshots/alb-tg.png)*

> *![CloudFormation stack](screenshots/cloudformation.png)*

> *![CodePipeline execution](screenshots/codepipeline.png)*

> *![Domain configuration](screenshots/domain.png)*

**Load balancing evidence** — two consecutive requests to the same URL, served by two different instances:

> *![Request served by instance 1](screenshots/Dashboard-01.png)*
>
> Hostname `ip-10-11-4-223`, request count 62

> *![Request served by instance 2](screenshots/Dashboard-02.png)*
>
> Hostname `ip-10-11-6-141`, request count 68 — different private IP, different hostname, different request count, confirming the ALB is distributing traffic across both instances rather than pinning to one.

---

## Conclusion

This project implements a secure, automated CI/CD pipeline on AWS — from a GitHub push through build, test, deployment, load balancing, and DNS — with concrete debugging examples (health check misconfiguration, target group stickiness, pipeline rollback) that demonstrate hands-on troubleshooting rather than a scripted walkthrough. The main gaps ahead of treating this as production-grade are containerisation, infrastructure as code, and more granular pipeline-level observability, all captured under Future Improvements.

---

## Author

**Lewis McManus**