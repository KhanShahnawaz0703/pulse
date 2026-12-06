# Pulse

Pulse is a monitoring system made for any application running in a cloud infrastructure.
## What it does

This system helps track the websites that's been visited including the one I made and therefore help me track the cost and billing of the whole system. It tracks the logs of every urls visited every 5 minutes with the help of Lambda \
function (serverless). 

## Architecture

```mermaid
flowchart LR
    S[EventBridge Scheduler<br/>every 5 min] -->|invokes| L[Lambda<br/>Python 3.13]
    L -->|PutItem| D[(DynamoDB<br/>pulse-check)]
    L -->|logs, 7 days| C[CloudWatch Logs]
    L -->|traces| X[X-Ray]
    T[Terraform state<br/>S3 + native locking] -.manages.-> S & L & D
```

## Tech stack

The project utilises the following services - Terraform, tflint, Checkov, bash scripting, python functions, AWS S3, AWS DynamoDB, AWS Cloutwatch, AWS Eventbridge.

## Design decisions

- Why serverless instead of a server?
Since this is a monitoring system which trackes the urls visited which doesn't require live monitering and therefore a serverless architecture fits perfectly here (since it requires occasional invocation)
- How is it kept inside the AWS Always Free tier?
Since the checker logic and invocation happens in lamnda function (serverless) it does require NAT gateway since the public access is not happening into our system and therefore it stays in free tier.
- How are permissions handled?
I'm following the least priviledge model in order to provide permissions to each services, currently the lambda function only has the invokation access and to manipulate the logs to insert data inside DynamoDB. 
- How is data kept from growing forever?
I'm utilizing a feature which is in-built in DynamoDB i.e. to remove old data after a specified time, How? By using TTL (Time to Live)
- How is the Terraform state protected?
I've enabled versioning for the S3 bucket (where the state file has been stored), also i've introduced a special block inside my terraform code of S3 i.e. "lifecycle" which prevents the destroying of the state file (even by mistake)
- How was security scanning handled?
First of all the security scan was made for the first time and whatever came out were categorized into two type - "cheap and fixable" & "costly and fixable" \
now the one's which were under free tier were fixed and standardized but the other 11 which were skipped were due to cost constraints.

## Usage

[The commands someone would run: bootstrap first, then pulse. And how to run pulse-report.sh.]
The order of execution would be setting up Bootstrap first, then the modules and lastly the main system inside pulseApp. All of these would be found under terraaform directory.

## Quality checks

terraform fmt
terraform fmt -check -recursive; echo "fmt: $?"
checkov -d . --compact --quiet       # goal: Failed 0, Skipped 11
fmt: 0
terraform scan results:

Passed checks: 40, Failed checks: 0, Skipped checks: 11

## What's next

[Honest roadmap: CI/CD with GitHub Actions, alerting when a site is down, Kubernetes + Prometheus/Grafana...]
Future work would be to add more application which could be handled by various Kubernetes pod deployment followed by the monitoring done by Prometheus+Grafana and the CI/CD pipeline would be powered by Github Actions.
