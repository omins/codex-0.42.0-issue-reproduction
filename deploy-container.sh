#!/usr/bin/env bash
set -euo pipefail

# Build/push Lambda container, optionally load locally without the fragile buildx --load step.

if [[ -f .env ]]; then
  set -a
  source .env
  set +a
fi

AWS_PROFILE=${AWS_PROFILE:-}
AWS_REGION=${AWS_REGION:-us-east-1}
ECR_REPOSITORY=${ECR_REPOSITORY:-}
IMAGE_TAG=${IMAGE_TAG:-latest}
FUNCTION_NAME=${1:-${LAMBDA_FUNCTION_NAME:-}}

# Build settings
PLATFORM=${PLATFORM:-linux/amd64}
BUILDER=${BUILDER:-default}
BUILD_MODE=${BUILD_MODE:-PUSH}
PROGRESS=${PROGRESS:-plain}
RETRIES=${RETRIES:-2}
TAR_PATH=${TAR_PATH:-out.docker.tar}

[[ -z "$AWS_PROFILE" ]] && { echo "Error: AWS_PROFILE not set"; exit 1; }
[[ -z "$ECR_REPOSITORY" ]] && { echo "Error: ECR_REPOSITORY not set"; exit 1; }
[[ -z "$FUNCTION_NAME" ]] && { echo "Error: Lambda function name not set"; exit 1; }

log() { printf "\n==> %s\n" "$*"; }

# Basic sanity
log "Builder info"
docker buildx use "$BUILDER" >/dev/null 2>&1 || true
docker buildx inspect --bootstrap || true

log "Logging into ECR..."
aws ecr get-login-password \
  --region "$AWS_REGION" \
  --profile "$AWS_PROFILE" \
  | docker login --username AWS --password-stdin "${ECR_REPOSITORY%/*}"

# Build function with retries
build_cmd_common=(
  docker buildx build .
  --builder "$BUILDER"
  --platform "$PLATFORM"
  --provenance=false
  --progress="$PROGRESS"
  -t "$ECR_REPOSITORY:$IMAGE_TAG"
)

do_build() {
  case "$BUILD_MODE" in
    PUSH)
      "${build_cmd_common[@]}" --push
      ;;
    LOAD)
      # direct --load (can be slow/flaky on Desktop; prefer TARLOAD)
      "${build_cmd_common[@]}" --load
      ;;
    TARLOAD)
      # build to tar, then docker load (more reliable than --load)
      "${build_cmd_common[@]}" --output=type=tar,dest="$TAR_PATH"
      log "docker load -i $TAR_PATH"
      docker load -i "$TAR_PATH"
      ;;
    *)
      echo "Unknown BUILD_MODE '$BUILD_MODE' (use PUSH|LOAD|TARLOAD)"; exit 2;;
  esac
}

do_build || { echo "Build failed"; exit 1; }

# If we pushed, get the digest from ECR; otherwise compute locally
get_digest() {
  if [[ "$BUILD_MODE" == "PUSH" ]]; then
    aws ecr describe-images \
      --repository-name "${ECR_REPOSITORY##*/}" \
      --image-ids imageTag="$IMAGE_TAG" \
      --query 'imageDetails[0].imageDigest' \
      --output text \
      --region "$AWS_REGION" \
      --profile "$AWS_PROFILE"
  else
    # Local digest via docker image inspect
    docker image inspect "$ECR_REPOSITORY:$IMAGE_TAG" \
      --format='{{index .RepoDigests 0}}' | awk -F@ '{print $2}'
  fi
}

log "Resolving image digest for tag '$IMAGE_TAG'..."
IMAGE_DIGEST=$(get_digest || true)
if [[ -z "${IMAGE_DIGEST:-}" || "$IMAGE_DIGEST" == "None" ]]; then
  echo "Error: Unable to determine image digest."; exit 1;
fi

IMAGE_URI="${ECR_REPOSITORY}@${IMAGE_DIGEST}"
log "Updating Lambda function '$FUNCTION_NAME' to image $IMAGE_URI..."
aws lambda update-function-code \
  --function-name "$FUNCTION_NAME" \
  --image-uri "$IMAGE_URI" \
  --region "$AWS_REGION" \
  --profile "$AWS_PROFILE" >/dev/null

log "Waiting for Lambda function update..."
aws lambda wait function-updated \
  --function-name "$FUNCTION_NAME" \
  --region "$AWS_REGION" \
  --profile "$AWS_PROFILE"

LAST_STATUS=$(aws lambda get-function-configuration \
  --function-name "$FUNCTION_NAME" \
  --query 'LastUpdateStatus' \
  --output text \
  --region "$AWS_REGION" \
  --profile "$AWS_PROFILE")

IMAGE_URI_DEPLOYED=$(aws lambda get-function \
  --function-name "$FUNCTION_NAME" \
  --query 'Code.ImageUri' \
  --output text \
  --region "$AWS_REGION" \
  --profile "$AWS_PROFILE")

log "Lambda update status: $LAST_STATUS"
echo "Deployed image: $IMAGE_URI_DEPLOYED"