#!/bin/bash
# Create a Cognito user for testing

set -e

# Creates the user in every deployed pool: CallCenterTraining-Web (Web UI) and
# CallCenterTraining-Connect (Connect Admin UI). Set STACK_NAME to target only one.
STACK_NAMES="${STACK_NAME:-CallCenterTraining-Web CallCenterTraining-Connect}"
EMAIL="${1}"
PASSWORD="${2}"
GROUP=""

# Parse optional --group flag
shift 2 2>/dev/null
while [[ $# -gt 0 ]]; do
    case "$1" in
        --group)
            GROUP="$2"
            shift 2
            ;;
        *)
            shift
            ;;
    esac
done

# Color output
RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m'

if [ -z "$EMAIL" ] || [ -z "$PASSWORD" ]; then
    echo -e "${RED}Usage:${NC} $0 <email> <password> [--group admin|trainee]"
    echo ""
    echo "Example:"
    echo "  $0 test@example.com Password123!"
    echo "  $0 admin@example.com Password123! --group admin"
    echo ""
    exit 1
fi

# Create or update the user in a single pool
upsert_user() {
    local USER_POOL_ID="$1"

    # Check if user already exists
    if aws cognito-idp admin-get-user \
      --user-pool-id "$USER_POOL_ID" \
      --username "$EMAIL" &> /dev/null; then

        echo -e "${BLUE}User already exists. Updating password...${NC}"

        aws cognito-idp admin-set-user-password \
          --user-pool-id "$USER_POOL_ID" \
          --username "$EMAIL" \
          --password "$PASSWORD" \
          --permanent

        echo -e "${GREEN}✓${NC} Password updated for $EMAIL"
    else
        echo -e "${BLUE}Creating new user...${NC}"

        aws cognito-idp admin-create-user \
          --user-pool-id "$USER_POOL_ID" \
          --username "$EMAIL" \
          --temporary-password "$PASSWORD" \
          --user-attributes Name=email,Value="$EMAIL" Name=email_verified,Value=true \
          --message-action SUPPRESS

        # Set permanent password
        aws cognito-idp admin-set-user-password \
          --user-pool-id "$USER_POOL_ID" \
          --username "$EMAIL" \
          --password "$PASSWORD" \
          --permanent

        echo -e "${GREEN}✓${NC} User created: $EMAIL"
    fi

    # Only pools that define the group (the Connect Admin UI pool has none)
    if [ -n "$GROUP" ]; then
        if aws cognito-idp get-group \
          --user-pool-id "$USER_POOL_ID" \
          --group-name "$GROUP" &> /dev/null; then

            echo -e "${BLUE}Adding user to group '${GROUP}'...${NC}"

            aws cognito-idp admin-add-user-to-group \
              --user-pool-id "$USER_POOL_ID" \
              --username "$EMAIL" \
              --group-name "$GROUP"

            echo -e "${GREEN}✓${NC} Added to group: $GROUP"
        else
            echo "Group '$GROUP' not defined in this pool, skipping"
        fi
    fi
}

echo "Email: $EMAIL"
FOUND=0

for STACK in $STACK_NAMES; do
    # Web stack exports UserPoolId, Connect stack exports AdminUserPoolId
    USER_POOL_ID=$(aws cloudformation describe-stacks \
      --stack-name "$STACK" \
      --query 'Stacks[0].Outputs[?OutputKey==`UserPoolId` || OutputKey==`AdminUserPoolId`].OutputValue | [0]' \
      --output text 2>/dev/null || true)

    if [ -z "$USER_POOL_ID" ] || [ "$USER_POOL_ID" = "None" ]; then
        echo "Skipping $STACK (stack or user pool not found)"
        continue
    fi

    echo ""
    echo -e "${BLUE}Creating Cognito user in $STACK ($USER_POOL_ID)...${NC}"
    upsert_user "$USER_POOL_ID"
    FOUND=1
done

if [ "$FOUND" -eq 0 ]; then
    echo -e "${RED}Error:${NC} Could not find a User Pool ID in stacks: $STACK_NAMES"
    exit 1
fi

echo ""
echo "Credentials:"
echo "  Email:    $EMAIL"
echo "  Password: $PASSWORD"
if [ -n "$GROUP" ]; then
    echo "  Group:    $GROUP"
fi
echo ""
echo -e "${GREEN}Done!${NC} You can now sign in to the application."
