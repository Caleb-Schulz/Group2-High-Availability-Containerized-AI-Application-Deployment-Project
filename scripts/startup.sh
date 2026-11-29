#!/usr/bin/env bash
set -Eeuo pipefail


REPO_URL="https://github.com/Caleb-Schulz/Group2-High-Availability-Containerized-AI-Application-Deployment-Project.git"
REPO_DIR="/opt/group2-app"
BRANCH="${GIT_BRANCH:-main}"

# The attached Google Cloud disk must use this device name.
TARGET_DEVICE="${TARGET_DEVICE:-/dev/disk/by-id/google-rag-data}"

LOG_FILE="/var/log/group2-startup.log"

exec > >(tee -a "$LOG_FILE") 2>&1

echo "=================================================="
echo "Group 2 startup started: $(date)"
echo "=================================================="

if [[ "$EUID" -ne 0 ]]; then
    echo "ERROR: Run this script as root." >&2
    exit 1
fi

# 1, Read the VM role from Google Compute Engine metadata


METADATA_URL="http://metadata.google.internal/computeMetadata/v1/instance/attributes/node-role"

NODE_ROLE=$(curl -fsS \
    -H "Metadata-Flavor: Google" \
    "$METADATA_URL" || true)

if [[ -z "$NODE_ROLE" ]]; then
    echo "ERROR: node-role metadata is missing."
    echo "Expected: web-01, ai-01, or db-01"
    exit 1
fi

echo "VM role: $NODE_ROLE"

case "$NODE_ROLE" in
    web-01|ai-01|db-01)
        ;;
    *)
        echo "ERROR: Unsupported VM role: $NODE_ROLE"
        exit 1
        ;;
esac

# 2. Install required system packages

echo "Installing system dependencies..."

export DEBIAN_FRONTEND=noninteractive

apt-get update

apt-get install -y \
    ca-certificates \
    curl \
    git \
    gnupg \
    lvm2 \
    python3 \
    python3-pip \
    python3-venv \
    jq

# 3. Install Docker Engine


echo "Installing Docker..."

install -m 0755 -d /etc/apt/keyrings

if [[ ! -f /etc/apt/keyrings/docker.asc ]]; then
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
        -o /etc/apt/keyrings/docker.asc
fi

chmod a+r /etc/apt/keyrings/docker.asc

. /etc/os-release

cat > /etc/apt/sources.list.d/docker.sources <<EOF
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: ${UBUNTU_CODENAME:-$VERSION_CODENAME}
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
EOF

apt-get update

apt-get install -y \
    docker-ce \
    docker-ce-cli \
    containerd.io \
    docker-buildx-plugin \
    docker-compose-plugin

systemctl enable docker
systemctl start docker

docker --version
docker compose version

# 4. Clone or update the GitHub repo

echo "Preparing application repository..."

if [[ ! -d "$REPO_DIR/.git" ]]; then
    echo "Cloning repository..."

    git clone \
        --branch "$BRANCH" \
        "$REPO_URL" \
        "$REPO_DIR"
else
    echo "Repository already exists. Updating..."

    git -C "$REPO_DIR" fetch origin
    git -C "$REPO_DIR" pull --ff-only origin "$BRANCH"
fi


# 5. Set script permissions


echo "Setting script permissions..."

if [[ -f "$REPO_DIR/scripts/setup_lvm.sh" ]]; then
    chmod +x "$REPO_DIR/scripts/setup_lvm.sh"
fi
# 6. Configure persistent storage on    database VM

if [[ "$NODE_ROLE" == "db-01" ]]; then

    echo "Database VM detected. Preparing LVM storage..."

    if [[ ! -f "$REPO_DIR/scripts/setup_lvm.sh" ]]; then
        echo "ERROR: scripts/setup_lvm.sh was not found."
        exit 1
    fi

    echo "Waiting for attached persistent disk..."

    ATTEMPTS=60

    until [[ -b "$TARGET_DEVICE" ]]; do
        if [[ "$ATTEMPTS" -le 0 ]]; then
            echo "ERROR: Persistent disk not found: $TARGET_DEVICE"
            echo "Check the Terraform disk attachment and device name."
            exit 1
        fi

        echo "Waiting for $TARGET_DEVICE..."
        sleep 2
        ATTEMPTS=$((ATTEMPTS - 1))
    done

    echo "Persistent disk detected: $TARGET_DEVICE"

    TARGET_DEVICE="$TARGET_DEVICE" \
        bash "$REPO_DIR/scripts/setup_lvm.sh"

    mountpoint -q /data/db
    mountpoint -q /models

    echo "Persistent storage successfully mounted."

    df -h /data/db /models
    sudo lvs || lvs

else
    echo "Skipping database LVM setup on $NODE_ROLE."
fi

# 7. Verify Docker and repository

echo "Verifying deployment prerequisites..."

systemctl is-active --quiet docker

git -C "$REPO_DIR" status --short

echo "=================================================="
echo "Startup completed successfully."
echo "VM role: $NODE_ROLE"
echo "Repository: $REPO_DIR"
echo "Log: $LOG_FILE"
echo "=================================================="
