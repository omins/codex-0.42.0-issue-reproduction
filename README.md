# Codex Issue Reproduction

A minimal FastAPI application for testing and debugging the OpenAI Codex CLI in AWS Lambda containerized environments.

## Overview

This project provides a FastAPI wrapper around the Codex CLI, designed **exclusively for AWS Lambda deployment**. It handles Lambda's read-only filesystem constraints, manages writable state in `/tmp`, and exposes diagnostic endpoints for troubleshooting Codex in the Lambda environment.

**Note**: This application cannot run locally as it relies on Lambda-specific runtime configurations and environment setup.

**Critical Requirement**: You must configure the `OPENAI_API_KEY` environment variable in your Lambda function for Codex authentication to work.

## Issue Being Reproduced

This repository is specifically designed to reproduce the following error when running Codex CLI version **0.42.0** in AWS Lambda:

```
Operation not permitted (os error 1)
```

This error occurs when Codex attempts to execute shell commands (such as `bash -lc 'ls'`, `find`, `echo`, etc.) in the Lambda environment. Despite proper configuration and authentication, all shell command executions fail with this permission error. Codex will attempt multiple different approaches and commands, but each attempt results in the same error.

## Features

- **Codex CLI Integration**: Execute Codex commands via REST API
- **Lambda-Optimized**: Handles read-only filesystem and environment constraints
- **Debug Endpoints**: Inspect Codex configuration and environment state
- **Containerized Deployment**: Docker-based Lambda deployment with multi-architecture support
- **Automatic Authentication**: Auto-login using `OPENAI_API_KEY` environment variable

## Architecture

```
app/
├── main.py                    # FastAPI application entry point
├── core/
│   ├── codex_runtime.py       # Lambda runtime utilities for Codex
│   └── config.py              # Logging configuration
└── api/
    └── routes/
        └── codex.py           # Codex API endpoints
```

## API Endpoints

### `GET /api/codex/debug`

Returns comprehensive environment and configuration information for debugging.

**Response**:

```json
{
  "codex_path": "/usr/local/bin/codex",
  "codex_exists": true,
  "codex_executable": true,
  "codex_home": "/tmp/codex-home",
  "codex_home_exists": true,
  "env_vars": { ... }
}
```

### `GET /api/codex/version`

Retrieves the Codex CLI version and execution environment details.

**Response**:

```json
{
  "codex": "codex 0.42.0",
  "returncode": 0,
  "stdout": "codex 0.42.0\n",
  "stderr": "",
  "codex_path": "/usr/local/bin/codex",
  "codex_home": "/tmp/codex-home"
}
```

### `POST /api/codex/run`

Executes a Codex command with the given query.

**Request**:

```json
{
  "query": "list all files in the current directory"
}
```

**Response**:

```json
{
  "stdout": "Output from codex execution"
}
```

## Deployment to AWS Lambda

This application is designed exclusively for AWS Lambda deployment.

### Prerequisites

- AWS CLI configured with appropriate credentials
- Docker with buildx support
- An existing Lambda function configured for container images
- An ECR repository to store the container image

### Required Environment Variables

#### Deployment Variables (`.env` file)

Create a `.env` file in the project root with your AWS configuration:

```bash
AWS_PROFILE=your-profile
AWS_REGION=us-east-1
ECR_REPOSITORY=123456789.dkr.ecr.us-east-1.amazonaws.com/your-repo
IMAGE_TAG=latest
LAMBDA_FUNCTION_NAME=your-function-name
```

#### Lambda Runtime Variables

Configure these in the Lambda function's environment variables (via AWS Console or IaC):

- **`OPENAI_API_KEY`** (required) - Your OpenAI API key for Codex authentication

### Lambda Function Configuration

Your Lambda function must be configured with:

- **Package type**: Container
- **Architecture**: `x86_64`
- **Memory**: At least 512 MB (recommended: 1024 MB for Codex operations)
- **Timeout**: At least 30 seconds (recommended: 60+ seconds for complex queries)
- **Execution role**: With permissions for CloudWatch Logs
- **Environment variables**: `OPENAI_API_KEY` must be set

### Deploy

```bash
./deploy-container.sh
```

The deployment script will:

1. Authenticate with AWS ECR
2. Build a multi-architecture Docker image
3. Push the image to ECR
4. Update the Lambda function with the new image
5. Wait for deployment completion

### Testing the Deployment

After deployment, test the endpoints in order:

1. **`GET /api/codex/debug`** - Verify environment and Codex installation
2. **`GET /api/codex/version`** - Confirm Codex CLI is executable
3. **`POST /api/codex/run`** - Test actual Codex execution

**Example using AWS Lambda Function URL or API Gateway**:

```bash
# Test debug endpoint
curl https://your-function-url.lambda-url.us-east-1.on.aws/api/codex/debug

# Test version endpoint
curl https://your-function-url.lambda-url.us-east-1.on.aws/api/codex/version

# Test run endpoint
curl -X POST https://your-function-url.lambda-url.us-east-1.on.aws/api/codex/run \
  -H "Content-Type: application/json" \
  -d '{"query": "list all files in the current directory"}'
```

**Example using direct Lambda invocation**:

```bash
aws lambda invoke \
  --function-name your-function-name \
  --payload '{"body": "{\"query\": \"echo hello\"}"}' \
  --region us-east-1 \
  response.json
```

## Configuration

### Codex Configuration

The Codex CLI is configured at Docker build time in `Dockerfile`:

```toml
model = "gpt-5-codex"
model_provider = "openai"

[model_providers.openai]
name = "OpenAI"
base_url = "https://api.openai.com/v1"
env_key = "OPENAI_API_KEY"
sandbox_mode = "danger-full-access"
```

### Lambda Runtime Behavior

The `codex_runtime.py` module handles Lambda-specific requirements:

- Creates writable `CODEX_HOME` in `/tmp`
- Copies bundled configuration from read-only filesystem
- Sets up XDG directories for cache and state
- Performs automatic authentication on cold start

## Dependencies

### Python Dependencies (requirements.txt)

- **fastapi** (0.115.14) - Web framework
- **uvicorn** (0.34.3) - ASGI server
- **pydantic** (2.11.9) - Data validation
- **mangum** (0.19.0) - AWS Lambda adapter for ASGI applications

### System Dependencies (installed in Dockerfile)

- **Codex CLI** (v0.42.0) - OpenAI Codex command-line interface
- **tar, gzip** - For extracting Codex binary
- **Python 3.12** - Lambda runtime base image

### AWS Infrastructure Requirements

- AWS Lambda function (container-based)
- Amazon ECR repository
- AWS CLI with configured credentials
- Docker with buildx support

## Lambda Environment

The container uses the official AWS Lambda Python 3.12 base image and installs:

- Python dependencies via `requirements.txt`
- Codex CLI binary (architecture-specific)
- Required system packages (tar, gzip)

## Step-by-Step Reproduction Guide

Follow these steps to reproduce the `Operation not permitted (os error 1)` error:

### Step 1: Deploy the Application

Complete the deployment following the [Deployment to AWS Lambda](#deployment-to-aws-lambda) section above. Ensure:

- Your `.env` file is configured with correct AWS credentials
- The Lambda function has `OPENAI_API_KEY` environment variable set
- The deployment completes successfully

### Step 2: Create a Lambda Function URL

1. Navigate to the AWS Lambda Console
2. Select your deployed Lambda function
3. Go to the **Configuration** tab
4. Click on **Function URL** in the left sidebar
5. Click **Create function URL**
6. Configure the function URL:
   - **Auth type**: Select `NONE` (for testing) or `AWS_IAM` (for production)
   - Click **Save**
7. Copy the generated Function URL (format: `https://xxx.lambda-url.us-east-1.on.aws/`)

### Step 3: Verify Basic Endpoints

Test that the Lambda function is working by calling the debug endpoint:

**Using curl**:

```bash
curl https://your-function-url.lambda-url.us-east-1.on.aws/api/codex/debug
```

**Using Postman**:

- Method: `GET`
- URL: `https://your-function-url.lambda-url.us-east-1.on.aws/api/codex/debug`
- Send the request and verify you get a successful response

### Step 4: Trigger the Error

Send a POST request to the `/api/codex/run` endpoint with the following body:

**Using curl**:

```bash
curl -X POST https://your-function-url.lambda-url.us-east-1.on.aws/api/codex/run \
  -H "Content-Type: application/json" \
  -d '{"query": "List all the directories in this repo"}'
```

**Using Postman**:

1. Create a new request
2. Set method to `POST`
3. Enter URL: `https://your-function-url.lambda-url.us-east-1.on.aws/api/codex/run`
4. Go to the **Body** tab
5. Select **raw** and choose **JSON** format
6. Enter the following JSON:
   ```json
   {
     "query": "List all the directories in this repo"
   }
   ```
7. Click **Send**

### Step 5: Observe the Error

The response should contain multiple `Operation not permitted (os error 1)` errors in the output. You'll see Codex attempting various shell commands, all failing with the same permission error:

**Expected Response Format**:

```json
{
  "stdout": "[2025-10-04T09:03:09] OpenAI Codex v0.42.0 (research preview)\n...\n[2025-10-04T09:03:11] exec bash -lc 'find . -type d -print | sort' in /var/task\n[2025-10-04T09:03:11] bash -lc 'find . -type d -print | sort' exited -1 in 0ms:\nOperation not permitted (os error 1)\n...\n[2025-10-04T09:03:21] exec bash -lc ls in /var/task\n[2025-10-04T09:03:21] bash -lc ls exited -1 in 0ms:\nOperation not permitted (os error 1)\n...\n[2025-10-04T09:03:32] exec bash -lc 'echo hello' in /var/task\n[2025-10-04T09:03:32] bash -lc 'echo hello' exited -1 in 0ms:\nOperation not permitted (os error 1)\n..."
}
```

**What You'll Observe**:

- Codex will attempt multiple different commands (`find`, `ls`, `pwd`, `echo`, Python scripts, etc.)
- Each command execution will fail with `exited -1` and `Operation not permitted (os error 1)`
- Codex will try different approaches (with/without `bash -lc`, different paths like `/var/task` and `/`)
- Eventually, Codex will respond that it cannot access the repository contents due to permission errors

This demonstrates the issue with Codex CLI version 0.42.0's shell command execution in the AWS Lambda environment.

## Troubleshooting

### Timeout errors

If Codex operations timeout, increase Lambda timeout configuration (recommended: 60+ seconds for complex queries)
