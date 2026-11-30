
#!/usr/bin/env bash
set -Eeuo pipefail

PROJECT_ID="${1:-group2-containerized-ai-app}"

echo "======================================"
echo " Starting Terraform Deployment"
echo " Project: ${PROJECT_ID}"
echo "======================================"

# Install Terraform if it is missing
if ! command -v terraform >/dev/null 2>&1; then
    echo "Terraform not found. Installing..."

    sudo apt-get update -y
    sudo apt-get install -y gnupg software-properties-common curl wget

    wget -O- https://apt.releases.hashicorp.com/gpg \
      | gpg --dearmor \
      | sudo tee /usr/share/keyrings/hashicorp-archive-keyring.gpg >/dev/null

    echo "deb [signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $(. /etc/os-release && echo "$VERSION_CODENAME") main" \
      | sudo tee /etc/apt/sources.list.d/hashicorp.list

    sudo apt-get update -y
    sudo apt-get install -y terraform
fi

echo "Terraform version:"
terraform version

# Initialize Terraform
echo "[1/4] Initializing Terraform..."
terraform init -input=false

# Validate configuration
echo "[2/4] Validating Terraform..."
terraform validate

# Generate deployment plan
echo "[3/4] Creating Terraform plan..."
terraform plan \
    -input=false \
    -var="project_id=${PROJECT_ID}" \
    -out=tfplan

# Apply deployment
echo "[4/4] Applying Terraform configuration..."
terraform apply -input=false -auto-approve tfplan

rm -f tfplan

echo "======================================"
echo " Terraform Deployment Completed!"
echo "======================================"
