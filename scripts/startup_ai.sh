#!/usr/bin/env bash
set -Eeuo pipefail

REPO_DIR="${REPO_DIR:-/opt/group2-app}"
STACK_FILE="$REPO_DIR/docker/docker-swarm.ai.yml"
MODELFILE="$REPO_DIR/docker/ollama/Modelfile"
OLLAMA_IMAGE="ollama/ollama:0.40.18"
MODELS_DIR="/models"
MANIFESTS="$MODELS_DIR/manifests/registry.ollama.ai/library"

echo "=========================================="
echo " AI TIER STARTUP"
echo "=========================================="

echo "=== [1/4] Configuring Docker Swarm ==="

if [ "$(docker info --format '{{.Swarm.LocalNodeState}}')" != "active" ]; then
    docker swarm init
else
    echo "Swarm already active."
fi

docker node update --label-add role=ai "$(docker info --format '{{.Swarm.NodeID}}')"

echo "=== [2/4] Preparing Models ==="

mkdir -p "$MODELS_DIR"

if [ -f "$MANIFESTS/qwen3.5/2b" ] && [ -f "$MANIFESTS/nomic-embed-text/latest" ] && [ -f "$MANIFESTS/qwen-rag/latest" ]; then
    echo "Models already present."
else
    docker rm -f ollama-setup >/dev/null 2>&1 || true
    docker run -d --name ollama-setup -v "$MODELS_DIR:/models" -e OLLAMA_MODELS=/models "$OLLAMA_IMAGE"

    TIMEOUT=60
    until docker exec ollama-setup ollama list >/dev/null 2>&1; do
        if [ "$TIMEOUT" -le 0 ]; then
            echo "ERROR: Ollama setup container did not start." >&2
            exit 1
        fi
        sleep 2
        TIMEOUT=$((TIMEOUT - 2))
    done

    docker exec ollama-setup ollama pull qwen3.5:2b
    docker exec ollama-setup ollama pull nomic-embed-text
    docker cp "$MODELFILE" ollama-setup:/tmp/Modelfile
    docker exec ollama-setup ollama create qwen-rag -f /tmp/Modelfile

    docker rm -f ollama-setup
fi

echo "=== [3/4] Deploying AI Stack ==="

docker stack deploy --detach=true -c "$STACK_FILE" ai

echo "=== [4/4] Waiting for Healthy Replicas ==="

TIMEOUT=600
until [ "$(docker ps -q --filter label=com.docker.swarm.service.name=ai_ollama --filter health=healthy | wc -l)" -ge 2 ]; do
    if [ "$TIMEOUT" -le 0 ]; then
        echo "ERROR: Ollama replicas not healthy after 10 minutes." >&2
        exit 1
    fi
    echo "Waiting for Ollama replicas..."
    sleep 15
    TIMEOUT=$((TIMEOUT - 15))
done

echo "=========================================="
echo " AI TIER READY"
echo "=========================================="
