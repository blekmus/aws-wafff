#!/bin/bash
set -e

# Setup colors usual script
GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

echo -e "${BLUE}Starting deployment for WAF Management Dashboard...${NC}"

cd terraform

# Terraform format and validate
echo -e "${BLUE}Formatting and validating Terraform...${NC}"
terraform fmt
terraform init
terraform validate

# Apply infrastructure
echo -e "${BLUE}Applying Terraform infrastructure...${NC}"
terraform apply -auto-approve

# Get outputs
echo -e "${BLUE}Fetching outputs...${NC}"
API_ENDPOINT=$(terraform output -raw api_endpoint)
CLOUDFRONT_DOMAIN=$(terraform output -raw cloudfront_domain)
FRONTEND_BUCKET=$(terraform output -raw frontend_bucket)

cd ..

echo -e "${BLUE}Updating Frontend API configuration...${NC}"
sed -i "s|const API_ENDPOINT = .*|const API_ENDPOINT = \"${API_ENDPOINT}\";|g" frontend/index.html

echo -e "${BLUE}Uploading Frontend to S3...${NC}"
aws s3 cp frontend/index.html s3://${FRONTEND_BUCKET}/index.html --content-type "text/html"

echo -e "${GREEN}Deployment Complete!${NC}"
echo -e "Dashboard URL: https://${CLOUDFRONT_DOMAIN}"