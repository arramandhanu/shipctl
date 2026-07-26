#!/usr/bin/env bash
#==============================================================================
# AWS Cloud Provider
#
# Handles deployments to AWS infrastructure:
# - ECR (Elastic Container Registry) for image storage
# - ECS (Elastic Container Service) for container orchestration
#
# Required environment variables:
#   AWS_ACCESS_KEY_ID     - AWS access key
#   AWS_SECRET_ACCESS_KEY - AWS secret key
#   AWS_REGION            - AWS region (default: us-east-1)
#   AWS_ECR_REGISTRY      - ECR registry URL
#   AWS_ECS_CLUSTER       - ECS cluster name
#
# Author: shipctl
# License: MIT
#==============================================================================

# AWS defaults
AWS_REGION="${AWS_REGION:-us-east-1}"
AWS_ECS_CLUSTER="${AWS_ECS_CLUSTER:-default}"

#------------------------------------------------------------------------------
# Validate AWS prerequisites
#------------------------------------------------------------------------------
validate_aws_prerequisites() {
    # Check for AWS CLI
    if ! command -v aws &>/dev/null; then
        log_error "AWS CLI is not installed"
        log_info "Install with: brew install awscli"
        return 1
    fi
    
    # Check AWS credentials
    if [[ -z "${AWS_ACCESS_KEY_ID:-}" ]] && [[ ! -f ~/.aws/credentials ]]; then
        log_error "AWS credentials not configured"
        log_info "Set AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY"
        log_info "Or configure: aws configure"
        return 1
    fi
    
    # Verify credentials work
    if ! aws sts get-caller-identity &>/dev/null; then
        log_error "AWS credentials are invalid"
        return 1
    fi
    
    log_success "AWS credentials validated"
    return 0
}

#------------------------------------------------------------------------------
# Login to ECR registry
#------------------------------------------------------------------------------
aws_ecr_login() {
    log_info "Logging into AWS ECR..."
    
    local registry="${AWS_ECR_REGISTRY:-}"
    
    if [[ -z "$registry" ]]; then
        # Get registry from account ID
        local account_id
        account_id=$(aws sts get-caller-identity --query Account --output text)
        registry="${account_id}.dkr.ecr.${AWS_REGION}.amazonaws.com"
        export AWS_ECR_REGISTRY="$registry"
    fi
    
    # Get login password and pipe to docker login
    aws ecr get-login-password --region "$AWS_REGION" | \
        docker login --username AWS --password-stdin "$registry" || {
        log_error "Failed to login to ECR"
        return 1
    }
    
    log_success "ECR login successful: $registry"
    return 0
}

#------------------------------------------------------------------------------
# Push image to ECR
#------------------------------------------------------------------------------
aws_ecr_push() {
    local source_image="$1"
    local target_image="$2"
    local tag="$3"
    
    local registry="${AWS_ECR_REGISTRY:-}"
    local full_target="${registry}/${target_image}:${tag}"
    
    log_info "Tagging image for ECR: ${full_target}"
    docker tag "${source_image}:${tag}" "$full_target" || {
        log_error "Failed to tag image"
        return 1
    }
    
    log_info "Pushing to ECR..."
    docker push "$full_target" || {
        log_error "Failed to push to ECR"
        return 1
    }
    
    log_success "Image pushed to ECR: $full_target"
    return 0
}

#------------------------------------------------------------------------------
# Create ECR repository if it doesn't exist
#------------------------------------------------------------------------------
aws_ecr_create_repo() {
    local repo_name="$1"
    
    if ! aws ecr describe-repositories --repository-names "$repo_name" &>/dev/null; then
        log_info "Creating ECR repository: $repo_name"
        aws ecr create-repository \
            --repository-name "$repo_name" \
            --image-scanning-configuration scanOnPush=true || {
            log_error "Failed to create ECR repository"
            return 1
        }
        log_success "ECR repository created"
    fi
    
    return 0
}

#------------------------------------------------------------------------------
# Resolve ECS container name for a service task definition
#------------------------------------------------------------------------------
aws_ecs_resolve_container_name() {
    local task_definition="$1"
    local container_name="$2"
    local service_name="$3"

    local resolved_name=""
    local container_count=""

    if [[ -n "$container_name" ]]; then
        resolved_name=$(aws ecs describe-task-definition \
            --task-definition "$task_definition" \
            --query "taskDefinition.containerDefinitions[?name==\`${container_name}\`].name | [0]" \
            --output text \
            --region "$AWS_REGION" 2>/dev/null)
        if [[ -n "$resolved_name" && "$resolved_name" != "None" ]]; then
            echo "$resolved_name"
            return 0
        fi
    fi

    if [[ -n "$service_name" ]]; then
        resolved_name=$(aws ecs describe-task-definition \
            --task-definition "$task_definition" \
            --query "taskDefinition.containerDefinitions[?name==\`${service_name}\`].name | [0]" \
            --output text \
            --region "$AWS_REGION" 2>/dev/null)
        if [[ -n "$resolved_name" && "$resolved_name" != "None" ]]; then
            echo "$resolved_name"
            return 0
        fi
    fi

    container_count=$(aws ecs describe-task-definition \
        --task-definition "$task_definition" \
        --query "length(taskDefinition.containerDefinitions)" \
        --output text \
        --region "$AWS_REGION" 2>/dev/null)

    if [[ "$container_count" == "1" ]]; then
        aws ecs describe-task-definition \
            --task-definition "$task_definition" \
            --query "taskDefinition.containerDefinitions[0].name" \
            --output text \
            --region "$AWS_REGION"
        return 0
    fi

    log_error "Unable to determine ECS container name for service '${service_name}'"
    log_info "Set {SERVICE}_CONTAINER_NAME to match the ECS task definition container name"
    return 1
}

#------------------------------------------------------------------------------
# Register a new ECS task definition revision with an updated image
#------------------------------------------------------------------------------
aws_ecs_register_task_definition_revision() {
    local task_definition="$1"
    local container_name="$2"
    local full_image="$3"

    local current_image=""
    current_image=$(aws ecs describe-task-definition \
        --task-definition "$task_definition" \
        --query "taskDefinition.containerDefinitions[?name==\`${container_name}\`].image | [0]" \
        --output text \
        --region "$AWS_REGION")

    if [[ -z "$current_image" || "$current_image" == "None" ]]; then
        log_error "Unable to resolve current image for container '${container_name}'"
        return 1
    fi

    local shared_image_count=""
    shared_image_count=$(aws ecs describe-task-definition \
        --task-definition "$task_definition" \
        --query "length(taskDefinition.containerDefinitions[?image==\`${current_image}\`])" \
        --output text \
        --region "$AWS_REGION")

    if [[ "${shared_image_count:-0}" -gt 1 ]]; then
        log_error "Multiple ECS containers share image '${current_image}'"
        log_info "Use unique container images or extend shipctl with explicit task-definition templating"
        return 1
    fi

    local container_definitions=""
    container_definitions=$(aws ecs describe-task-definition \
        --task-definition "$task_definition" \
        --query "taskDefinition.containerDefinitions" \
        --output json \
        --region "$AWS_REGION") || return 1

    local updated_container_definitions=""
    updated_container_definitions=$(printf '%s\n' "$container_definitions" | \
        sed "s|\"image\": \"${current_image}\"|\"image\": \"${full_image}\"|")

    if [[ "$updated_container_definitions" == "$container_definitions" ]]; then
        log_error "Failed to update ECS container image in task definition"
        return 1
    fi

    local family=""
    family=$(aws ecs describe-task-definition \
        --task-definition "$task_definition" \
        --query "taskDefinition.family" \
        --output text \
        --region "$AWS_REGION")

    local task_role_arn=""
    task_role_arn=$(aws ecs describe-task-definition \
        --task-definition "$task_definition" \
        --query "taskDefinition.taskRoleArn" \
        --output text \
        --region "$AWS_REGION" 2>/dev/null || true)

    local execution_role_arn=""
    execution_role_arn=$(aws ecs describe-task-definition \
        --task-definition "$task_definition" \
        --query "taskDefinition.executionRoleArn" \
        --output text \
        --region "$AWS_REGION" 2>/dev/null || true)

    local network_mode=""
    network_mode=$(aws ecs describe-task-definition \
        --task-definition "$task_definition" \
        --query "taskDefinition.networkMode" \
        --output text \
        --region "$AWS_REGION" 2>/dev/null || true)

    local requires_compatibilities=""
    requires_compatibilities=$(aws ecs describe-task-definition \
        --task-definition "$task_definition" \
        --query "taskDefinition.requiresCompatibilities" \
        --output json \
        --region "$AWS_REGION" 2>/dev/null || true)

    local cpu=""
    cpu=$(aws ecs describe-task-definition \
        --task-definition "$task_definition" \
        --query "taskDefinition.cpu" \
        --output text \
        --region "$AWS_REGION" 2>/dev/null || true)

    local memory=""
    memory=$(aws ecs describe-task-definition \
        --task-definition "$task_definition" \
        --query "taskDefinition.memory" \
        --output text \
        --region "$AWS_REGION" 2>/dev/null || true)

    local volumes=""
    volumes=$(aws ecs describe-task-definition \
        --task-definition "$task_definition" \
        --query "taskDefinition.volumes" \
        --output json \
        --region "$AWS_REGION" 2>/dev/null || true)

    local placement_constraints=""
    placement_constraints=$(aws ecs describe-task-definition \
        --task-definition "$task_definition" \
        --query "taskDefinition.placementConstraints" \
        --output json \
        --region "$AWS_REGION" 2>/dev/null || true)

    local pid_mode=""
    pid_mode=$(aws ecs describe-task-definition \
        --task-definition "$task_definition" \
        --query "taskDefinition.pidMode" \
        --output text \
        --region "$AWS_REGION" 2>/dev/null || true)

    local ipc_mode=""
    ipc_mode=$(aws ecs describe-task-definition \
        --task-definition "$task_definition" \
        --query "taskDefinition.ipcMode" \
        --output text \
        --region "$AWS_REGION" 2>/dev/null || true)

    local proxy_configuration=""
    proxy_configuration=$(aws ecs describe-task-definition \
        --task-definition "$task_definition" \
        --query "taskDefinition.proxyConfiguration" \
        --output json \
        --region "$AWS_REGION" 2>/dev/null || true)

    local inference_accelerators=""
    inference_accelerators=$(aws ecs describe-task-definition \
        --task-definition "$task_definition" \
        --query "taskDefinition.inferenceAccelerators" \
        --output json \
        --region "$AWS_REGION" 2>/dev/null || true)

    local ephemeral_storage=""
    ephemeral_storage=$(aws ecs describe-task-definition \
        --task-definition "$task_definition" \
        --query "taskDefinition.ephemeralStorage" \
        --output json \
        --region "$AWS_REGION" 2>/dev/null || true)

    local runtime_platform=""
    runtime_platform=$(aws ecs describe-task-definition \
        --task-definition "$task_definition" \
        --query "taskDefinition.runtimePlatform" \
        --output json \
        --region "$AWS_REGION" 2>/dev/null || true)

    local register_args=(
        ecs register-task-definition
        --family "$family"
        --container-definitions "$updated_container_definitions"
        --region "$AWS_REGION"
    )

    [[ -n "$task_role_arn" && "$task_role_arn" != "None" ]] && register_args+=(--task-role-arn "$task_role_arn")
    [[ -n "$execution_role_arn" && "$execution_role_arn" != "None" ]] && register_args+=(--execution-role-arn "$execution_role_arn")
    [[ -n "$network_mode" && "$network_mode" != "None" ]] && register_args+=(--network-mode "$network_mode")
    [[ -n "$requires_compatibilities" && "$requires_compatibilities" != "null" && "$requires_compatibilities" != "[]" ]] && register_args+=(--requires-compatibilities "$requires_compatibilities")
    [[ -n "$cpu" && "$cpu" != "None" ]] && register_args+=(--cpu "$cpu")
    [[ -n "$memory" && "$memory" != "None" ]] && register_args+=(--memory "$memory")
    [[ -n "$volumes" && "$volumes" != "null" ]] && register_args+=(--volumes "$volumes")
    [[ -n "$placement_constraints" && "$placement_constraints" != "null" && "$placement_constraints" != "[]" ]] && register_args+=(--placement-constraints "$placement_constraints")
    [[ -n "$pid_mode" && "$pid_mode" != "None" ]] && register_args+=(--pid-mode "$pid_mode")
    [[ -n "$ipc_mode" && "$ipc_mode" != "None" ]] && register_args+=(--ipc-mode "$ipc_mode")
    [[ -n "$proxy_configuration" && "$proxy_configuration" != "null" ]] && register_args+=(--proxy-configuration "$proxy_configuration")
    [[ -n "$inference_accelerators" && "$inference_accelerators" != "null" && "$inference_accelerators" != "[]" ]] && register_args+=(--inference-accelerators "$inference_accelerators")
    [[ -n "$ephemeral_storage" && "$ephemeral_storage" != "null" ]] && register_args+=(--ephemeral-storage "$ephemeral_storage")
    [[ -n "$runtime_platform" && "$runtime_platform" != "null" ]] && register_args+=(--runtime-platform "$runtime_platform")

    aws "${register_args[@]}" \
        --query "taskDefinition.taskDefinitionArn" \
        --output text
}

#------------------------------------------------------------------------------
# Deploy to ECS
#------------------------------------------------------------------------------
aws_ecs_deploy() {
    local image="$1"
    local tag="$2"
    local service_name="$3"
    local container_name="${4:-$service_name}"
    local cluster="${5:-$AWS_ECS_CLUSTER}"
    
    log_info "Deploying to ECS: ${service_name}"
    
    local registry="${AWS_ECR_REGISTRY:-}"
    local full_image="${registry}/${image}:${tag}"
    local current_task_def=""
    local resolved_container_name=""
    local new_task_def=""

    current_task_def=$(aws ecs describe-services \
        --cluster "$cluster" \
        --services "$service_name" \
        --query 'services[0].taskDefinition' \
        --output text \
        --region "$AWS_REGION") || {
        log_error "Failed to resolve ECS service task definition"
        return 1
    }

    if [[ -z "$current_task_def" || "$current_task_def" == "None" ]]; then
        log_error "ECS service '${service_name}' was not found in cluster '${cluster}'"
        return 1
    fi

    resolved_container_name=$(aws_ecs_resolve_container_name "$current_task_def" "$container_name" "$service_name") || return 1
    new_task_def=$(aws_ecs_register_task_definition_revision "$current_task_def" "$resolved_container_name" "$full_image") || {
        log_error "Failed to register updated ECS task definition"
        return 1
    }
    
    log_info "Updating ECS service to task definition: ${new_task_def}"
    aws ecs update-service \
        --cluster "$cluster" \
        --service "$service_name" \
        --task-definition "$new_task_def" \
        --region "$AWS_REGION" || {
        log_error "Failed to update ECS service"
        return 1
    }
    
    log_success "ECS deployment initiated for: $service_name"
    
    # Wait for deployment to stabilize
    log_info "Waiting for service to stabilize..."
    aws ecs wait services-stable \
        --cluster "$cluster" \
        --services "$service_name" \
        --region "$AWS_REGION" || {
        log_warn "Service may not be fully stable"
    }
    
    return 0
}

#------------------------------------------------------------------------------
# Get ECS service status
#------------------------------------------------------------------------------
aws_ecs_status() {
    local service_name="$1"
    local cluster="${2:-$AWS_ECS_CLUSTER}"
    
    aws ecs describe-services \
        --cluster "$cluster" \
        --services "$service_name" \
        --query 'services[0].{Status: status, Running: runningCount, Desired: desiredCount}' \
        --output table \
        --region "$AWS_REGION"
}

#------------------------------------------------------------------------------
# Rollback ECS service (stop current deployment)
#------------------------------------------------------------------------------
aws_ecs_rollback() {
    local service_name="$1"
    local cluster="${2:-$AWS_ECS_CLUSTER}"
    
    log_info "Rolling back ECS service: $service_name"
    
    local current_task_def
    current_task_def=$(aws ecs describe-services \
        --cluster "$cluster" \
        --services "$service_name" \
        --query 'services[0].taskDefinition' \
        --output text \
        --region "$AWS_REGION")

    if [[ -z "$current_task_def" || "$current_task_def" == "None" ]]; then
        log_error "Unable to determine current ECS task definition"
        return 1
    fi

    local family revision previous_task_def
    family=$(aws ecs describe-task-definition \
        --task-definition "$current_task_def" \
        --query 'taskDefinition.family' \
        --output text \
        --region "$AWS_REGION")
    revision=$(aws ecs describe-task-definition \
        --task-definition "$current_task_def" \
        --query 'taskDefinition.revision' \
        --output text \
        --region "$AWS_REGION")
    previous_task_def=$(aws ecs list-task-definitions \
        --family-prefix "$family" \
        --sort DESC \
        --status ACTIVE \
        --query "taskDefinitionArns[?contains(@, \`${family}:\`) && @!=\`${current_task_def}\`] | [0]" \
        --output text \
        --region "$AWS_REGION")

    if [[ -z "$previous_task_def" || "$previous_task_def" == "None" ]]; then
        if [[ -n "$revision" && "$revision" != "None" && "$revision" != "1" ]]; then
            previous_task_def="${family}:$((revision - 1))"
        else
            log_error "No previous ECS task definition revision found"
            return 1
        fi
    fi

    log_info "Reverting ECS service to task definition: ${previous_task_def}"
    aws ecs update-service \
        --cluster "$cluster" \
        --service "$service_name" \
        --task-definition "$previous_task_def" \
        --region "$AWS_REGION" || {
        log_error "Failed to rollback ECS service"
        return 1
    }
    
    log_success "ECS rollback initiated"
    return 0
}

#------------------------------------------------------------------------------
# Dry-run AWS deployment preview
#------------------------------------------------------------------------------
aws_deploy_dry_run() {
    local image="$1"
    local tag="$2"
    local service_name="$3"
    local cluster="${4:-$AWS_ECS_CLUSTER}"
    
    local registry="${AWS_ECR_REGISTRY:-}"
    local full_image="${registry}/${image}:${tag}"
    
    echo -e "${CYAN}[DRY-RUN] AWS ECS Deployment${RESET}"
    echo ""
    echo "  Region:      ${AWS_REGION}"
    echo "  Registry:    ${registry}"
    echo "  Image:       ${full_image}"
    echo "  Cluster:     ${cluster}"
    echo "  Service:     ${service_name}"
    echo ""
    echo "  Commands to execute:"
    echo "    1. aws ecr get-login-password | docker login ..."
    echo "    2. docker tag ${image}:${tag} ${full_image}"
    echo "    3. docker push ${full_image}"
    echo "    4. aws ecs register-task-definition --family ... --container-definitions ..."
    echo "    5. aws ecs update-service --cluster ${cluster} --service ${service_name} --task-definition <new-revision>"
    echo ""
}
