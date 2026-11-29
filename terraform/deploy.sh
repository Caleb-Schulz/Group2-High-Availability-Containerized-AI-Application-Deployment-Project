set -Eeuo pipefail

PROJECT_ID="${1:-group2-containerized-ai-app}"

echo "======================================"
echo " Starting Terraform Deployment"
echo " Project: ${PROJECT_ID}"
echo "======================================"

# Ensure Terraform is installed
if ! command -v terraform &> /dev/null; then
    echo "ERROR: Terraform is not installed."
    exit 1
fi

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
