#!/usr/bin/env bash
#==============================================================================
# SHIPCTL - BASH AUTOCOMPLETION
#
# Installation:
#   source /path/to/shipctl/completions/shipctl.bash
#
# Add to your shell profile (~/.bashrc) for persistent completion.
#==============================================================================

_shipctl_completions() {
    local cur prev opts services config_file deploy_root
    
    COMPREPLY=()
    cur="${COMP_WORDS[COMP_CWORD]}"
    prev="${COMP_WORDS[COMP_CWORD-1]}"
    
    # Find deploy root (where shipctl is located)
    deploy_root=""
    for word in "${COMP_WORDS[@]}"; do
        if [[ "$word" == *shipctl* ]]; then
            deploy_root=$(dirname "$word")
            break
        fi
    done
    
    # Fallback: check current directory
    if [[ -z "$deploy_root" && -f "./shipctl" ]]; then
        deploy_root="."
    fi
    
    # All available options
    opts="-h --help -v --version -l --list -a --all -e --env -t --tag -c --config -n --dry-run -y --yes --skip-checks --build-only --deploy-only --rollback --no-logs --local --orchestrator --provider --stack --cluster --namespace init doctor status logs history stats catalog portal gitops rbac"

    # Commands that need sub-command completion
    local commands="init doctor status logs history stats catalog portal gitops rbac"

    # Handle option arguments
    case "${prev}" in
        -e|--env)
            COMPREPLY=( $(compgen -W "staging production development" -- "${cur}") )
            return 0
            ;;
        -t|--tag)
            # Suggest git tags or recent commits
            if command -v git &>/dev/null; then
                local tags=$(git tag -l 2>/dev/null | head -20)
                local commits=$(git log --oneline -10 2>/dev/null | awk '{print $1}')
                COMPREPLY=( $(compgen -W "${tags} ${commits}" -- "${cur}") )
            fi
            return 0
            ;;
        -c|--config)
            # Complete file paths
            COMPREPLY=( $(compgen -f -- "${cur}") )
            return 0
            ;;
        --orchestrator)
            COMPREPLY=( $(compgen -W "compose swarm kubernetes k8s" -- "${cur}") )
            return 0
            ;;
        --provider)
            COMPREPLY=( $(compgen -W "local aws gcp azure alibaba" -- "${cur}") )
            return 0
            ;;
        --stack|--namespace)
            # No sensible default completions for stack names
            return 0
            ;;
        --cluster)
            # Try to list k8s contexts if kubectl available
            if command -v kubectl &>/dev/null; then
                local contexts=$(kubectl config get-contexts -o name 2>/dev/null)
                COMPREPLY=( $(compgen -W "${contexts}" -- "${cur}") )
            fi
            return 0
            ;;
        # Sub-commands
        catalog)
            COMPREPLY=( $(compgen -W "list register search sync export get update unregister" -- "${cur}") )
            return 0
            ;;
        portal)
            COMPREPLY=( $(compgen -W "start open generate" -- "${cur}") )
            return 0
            ;;
        gitops)
            COMPREPLY=( $(compgen -W "init generate capture diff drift sync watch" -- "${cur}") )
            return 0
            ;;
        rbac)
            COMPREPLY=( $(compgen -W "users add-user remove-user update-user audit check whoami" -- "${cur}") )
            return 0
            ;;
    esac
    
    # If current word starts with dash, complete options
    if [[ "${cur}" == -* ]]; then
        COMPREPLY=( $(compgen -W "${opts}" -- "${cur}") )
        return 0
    fi
    
    # Try to load services from config
    services=""
    
    # Check multiple config locations
    for cfg in "./deploy.env" "${HOME}/.config/shipctl/services.env" "${deploy_root}/config/services.env"; do
        if [[ -f "$cfg" ]]; then
            services=$(grep -E "^SERVICES=" "$cfg" 2>/dev/null | cut -d= -f2 | tr -d '"' | tr ',' ' ')
            break
        fi
    done
    
    # Fallback services if config not found
    if [[ -z "$services" ]]; then
        services="frontend backend api"
    fi

    # Complete service names and commands
    COMPREPLY=( $(compgen -W "${services} ${commands}" -- "${cur}") )
    return 0
}

# Register completion for shipctl and common invocation patterns
complete -F _shipctl_completions shipctl
complete -F _shipctl_completions ./shipctl
