#!/usr/bin/env bash
set -euo pipefail
SERVICE=$1; FAMILY=$2; CONTAINER=$3; REPO=$4     # e.g. tm-backend travelmemory-backend backend travelmemory-backend
CLUSTER=${CLUSTER:-travelmemory-cluster}
IMAGE="$REGISTRY/$REPO:$IMAGE_TAG"

# remember the running revision for rollback
aws ecs describe-services --cluster "$CLUSTER" --services "$SERVICE" \
  --query 'services[0].taskDefinition' --output text > "prev-$SERVICE.txt"

# copy the current task definition, change only the image
aws ecs describe-task-definition --task-definition "$FAMILY" --query taskDefinition > "td-$SERVICE.json"
jq --arg IMG "$IMAGE" --arg C "$CONTAINER" '
  .containerDefinitions |= map(if .name == $C then .image = $IMG else . end)
  | del(.taskDefinitionArn, .revision, .status, .requiresAttributes,
        .compatibilities, .registeredAt, .registeredBy)' "td-$SERVICE.json" > "td-$SERVICE-new.json"

NEW_TD=$(aws ecs register-task-definition --cli-input-json "file://td-$SERVICE-new.json" \
  --query 'taskDefinition.taskDefinitionArn' --output text)

aws ecs update-service --cluster "$CLUSTER" --service "$SERVICE" --task-definition "$NEW_TD" > /dev/null
aws ecs wait services-stable --cluster "$CLUSTER" --services "$SERVICE"
echo "$SERVICE is stable on $NEW_TD"
