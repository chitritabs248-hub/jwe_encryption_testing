#!/usr/bin/env bash
# =============================================================================
# JWE Encrypted Container Image Verification Script
# =============================================================================
set -euo pipefail

ORIGINAL_DIR="$(pwd)"

# Show Help Documentation Function
show_help() {
    echo "========================================================================="
    echo "                RED HAT QUAY — JWE VERIFICATION SCRIPT                   "
    echo "========================================================================="
    echo "This script automates the full end-to-end cryptographic verification of"
    echo "JSON Web Encryption (JWE) container images on Red Hat Quay registries."
    echo ""
    echo "USAGE:"
    echo "  ./verify-jwe-encryption.sh [FLAGS]"
    echo ""
    echo "FLAGS:"
    echo "  -h, --help    Show this help message and exit"
    echo ""
    echo "SUPPORTED ENVIRONMENT VARIABLES (FOR AUTOMATED/CI RUNS):"
    echo "  You can export these variables beforehand to bypass the interactive"
    echo "  wizard prompts (perfect for non-interactive runners & CI/CD pipelines):"
    echo ""
    echo "  Variable Name           Description                                 Default Value"
    echo "  ---------------------------------------------------------------------------------"
    echo "  PLAYWRIGHT_BASE_URL     The full URL of your target Quay registry   https://example-registry-quay-openshift-operators.apps.quayautomation.163-107-88-48.nip.io"
    echo "  QUAY_ADMIN_USERNAME     Admin/Superuser username for authentication quay"
    echo "  QUAY_ADMIN_PASSWORD     Password for the Quay Admin username        password"
    echo "  UPSTREAM_IMAGE          Upstream reference image to pull & encrypt  quay.io/quay/busybox:latest"
    echo "  TARGET_REPO             The target repository path in your Quay     quay/encryptedrepo/[image_name]"
    echo "                          registry (auto-computed from image name)"
    echo ""
    echo "EXAMPLES:"
    echo "  # Run interactively (Wizard Mode):"
    echo "    ./verify-jwe-encryption.sh"
    echo ""
    echo "  # Run fully automated (CI/CD Mode) with overrides:"
    echo "    export PLAYWRIGHT_BASE_URL=\"https://my-quay-registry.com\""
    echo "    export QUAY_ADMIN_USERNAME=\"admin\""
    echo "    export QUAY_ADMIN_PASSWORD=\"MySecretPass123\""
    echo "    export UPSTREAM_IMAGE=\"registry.access.redhat.com/ubi9/ubi-minimal:latest\""
    echo "    ./verify-jwe-encryption.sh"
    echo "========================================================================="
    exit 0
}

# Check for help flags
if [[ "${1:-}" == "-h" ]] || [[ "${1:-}" == "--help" ]]; then
    show_help
fi

# 1. Host OS Auto-Detection & Prerequisites Installation
install_prerequisites() {
    local missing_cmds=()
    for cmd in skopeo openssl jq; do
        if ! command -v "$cmd" &> /dev/null; then
            missing_cmds+=("$cmd")
        fi
    done

    if [ ${#missing_cmds[@]} -eq 0 ]; then
        echo "All prerequisites (skopeo, openssl, jq) are already installed."
        return 0
    fi

    echo "Missing prerequisites identified: ${missing_cmds[*]}"
    echo "Attempting automated installation..."

    # Detect OS
    if [[ "$OSTYPE" == "darwin"* ]]; then
        echo "Detected macOS environment."
        if ! command -v brew &> /dev/null; then
            echo "Error: Homebrew (brew) is required to install prerequisites on macOS. Please install Homebrew first." >&2
            exit 1
        fi
        for p in "${missing_cmds[@]}"; do
            echo "Installing $p via Homebrew..."
            brew install "$p"
        done
    elif [ -f /etc/os-release ]; then
        . /etc/os-release
        echo "Detected Linux environment ($NAME)."
        
        if command -v dnf &> /dev/null; then
            echo "Using DNF package manager..."
            sudo dnf install -y "${missing_cmds[@]}"
        elif command -v yum &> /dev/null; then
            echo "Using YUM package manager..."
            sudo yum install -y "${missing_cmds[@]}"
        elif command -v apt-get &> /dev/null; then
            echo "Using APT package manager..."
            sudo apt-get update && sudo apt-get install -y "${missing_cmds[@]}"
        else
            echo "Error: Unsupported package manager. Please install ${missing_cmds[*]} manually." >&2
            exit 1
        fi
    else
        echo "Error: Unknown operating system. Please install ${missing_cmds[*]} manually." >&2
        exit 1
    fi
}

# Run prerequisite installations
echo "=== 1. Checking and Installing Prerequisites ==="
install_prerequisites

# 2. Check OpenShift login status
echo "=== 2. Verifying OpenShift Cluster Login Status ==="
if ! command -v oc &> /dev/null; then
    echo "Info: 'oc' CLI tool is not installed. Skipping cluster authentication checks."
else
    if ! oc whoami &> /dev/null; then
        echo "-------------------------------------------------------------------------"
        echo "WARNING: You do not appear to be logged into an active OpenShift cluster."
        echo "Please ensure you have authenticated by running:"
        echo "  oc login --server=<url> -u <username> -p <password>"
        echo "-------------------------------------------------------------------------"
    else
        echo "Active OpenShift connection confirmed. Logged in as: $(oc whoami)"
    fi
fi

# 3. JWE Encryption Verification Wizard
echo "========================================================================="
echo "                RED HAT QUAY — JWE VERIFICATION WIZARD                   "
echo "========================================================================="
echo "Configure your Quay Registry parameters. Press [Enter] to accept defaults."
echo ""

# Prompt for PLAYWRIGHT_BASE_URL
DEFAULT_URL="https://example-registry-quay-openshift-operators.apps.quayautomation.163-107-88-48.nip.io"
if [ -z "${PLAYWRIGHT_BASE_URL:-}" ]; then
    if [ -t 0 ]; then
        read -rp "1. Enter Quay Registry Base URL [$DEFAULT_URL]: " input_url
        PLAYWRIGHT_BASE_URL="${input_url:-$DEFAULT_URL}"
    else
        PLAYWRIGHT_BASE_URL="$DEFAULT_URL"
        echo "1. Quay Registry Base URL (non-interactive mode): $PLAYWRIGHT_BASE_URL"
    fi
else
    echo "1. Quay Registry Base URL (from env): $PLAYWRIGHT_BASE_URL"
fi

# Prompt for QUAY_ADMIN_USERNAME
DEFAULT_USER="quay"
if [ -z "${QUAY_ADMIN_USERNAME:-}" ]; then
    if [ -t 0 ]; then
        read -rp "2. Enter Quay Admin Username [$DEFAULT_USER]: " input_user
        QUAY_ADMIN_USERNAME="${input_user:-$DEFAULT_USER}"
    else
        QUAY_ADMIN_USERNAME="$DEFAULT_USER"
        echo "2. Quay Admin Username (non-interactive mode): $QUAY_ADMIN_USERNAME"
    fi
else
    echo "2. Quay Admin Username (from env): $QUAY_ADMIN_USERNAME"
fi

# Prompt for QUAY_ADMIN_PASSWORD
DEFAULT_PASS="password"
if [ -z "${QUAY_ADMIN_PASSWORD:-}" ]; then
    if [ -t 0 ]; then
        # Read password silently
        read -rsp "3. Enter Quay Admin Password [default: password]: " input_pass
        echo ""
        QUAY_ADMIN_PASSWORD="${input_pass:-$DEFAULT_PASS}"
    else
        QUAY_ADMIN_PASSWORD="$DEFAULT_PASS"
        echo "3. Quay Admin Password (non-interactive mode): ********"
    fi
else
    echo "3. Quay Admin Password (from env): ********"
fi

# Prompt for UPSTREAM_IMAGE
DEFAULT_IMG="quay.io/quay/busybox:latest"
if [ -z "${UPSTREAM_IMAGE:-}" ]; then
    if [ -t 0 ]; then
        read -rp "4. Enter Upstream Reference Image to Test [$DEFAULT_IMG]: " input_img
        UPSTREAM_IMAGE="${input_img:-$DEFAULT_IMG}"
    else
        UPSTREAM_IMAGE="$DEFAULT_IMG"
        echo "4. Upstream Reference Image (non-interactive mode): $UPSTREAM_IMAGE"
    fi
else
    echo "4. Upstream Reference Image (from env): $UPSTREAM_IMAGE"
fi

# Dynamically extract the tag and base name of the upstream image to default the target repo name
if [[ "$UPSTREAM_IMAGE" == *":"* ]]; then
    TAG="${UPSTREAM_IMAGE##*:}"
    UPSTREAM_BASE="${UPSTREAM_IMAGE%:*}"
else
    TAG="latest"
    UPSTREAM_BASE="$UPSTREAM_IMAGE"
fi
UPSTREAM_NAME="${UPSTREAM_BASE##*/}"

DEFAULT_REPO="quay/encryptedrepo/$UPSTREAM_NAME"
if [ -z "${TARGET_REPO:-}" ]; then
    if [ -t 0 ]; then
        read -rp "5. Enter Target Repository inside Quay [$DEFAULT_REPO]: " input_repo
        TARGET_REPO="${input_repo:-$DEFAULT_REPO}"
    else
        TARGET_REPO="$DEFAULT_REPO"
        echo "5. Target Repository inside Quay (non-interactive mode): $TARGET_REPO"
    fi
else
    echo "5. Target Repository inside Quay (from env): $TARGET_REPO"
fi

echo ""
echo "-------------------------------------------------------------------------"
echo "✔ Configuration Set:"
echo "  URL:          $PLAYWRIGHT_BASE_URL"
echo "  Username:     $QUAY_ADMIN_USERNAME"
echo "  Source Image: $UPSTREAM_IMAGE"
echo "  Target Repo:  $TARGET_REPO:$TAG"
echo "-------------------------------------------------------------------------"
echo ""

# 4. Environment Configurations
REGISTRY_URL="$PLAYWRIGHT_BASE_URL"
REGISTRY_HOST="${REGISTRY_URL#https://}" # Strip https:// prefix if present
REGISTRY_HOST="${REGISTRY_HOST#http://}"  # Strip http:// prefix if present

USERNAME="$QUAY_ADMIN_USERNAME"
PASSWORD="$QUAY_ADMIN_PASSWORD"

KEYS_DIR="$ORIGINAL_DIR/jwe-keys"
mkdir -p "$KEYS_DIR"

# Create temporary directory for local work (Ensures Idempotency & Clean Workspace)
WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT
cd "$WORKDIR"

# 5. Authenticating with Target Quay Registry
echo "=== 3. Authenticating with Quay Registry ==="
skopeo login --tls-verify=false --username "$USERNAME" --password "$PASSWORD" "$REGISTRY_HOST"

# 6. Generating RSA Key Pair for JWE Encryption
echo "=== 4. Generating RSA Key Pair ==="
openssl genrsa --out "$KEYS_DIR/private-key.pem" 2048
openssl rsa -in "$KEYS_DIR/private-key.pem" -pubout -out "$KEYS_DIR/public-key.pem"

echo "✔ Cryptographic keys successfully generated and saved inside:"
echo "  • Private Key: $KEYS_DIR/private-key.pem"
echo "  • Public Key:  $KEYS_DIR/public-key.pem"
echo ""

# 7. Pulling Upstream Busybox Image Locally
echo "=== 5. Pulling Upstream Image to Local OCI Layout ==="
skopeo copy --src-tls-verify=true "docker://$UPSTREAM_IMAGE" oci:local-image:latest

# 8. Encrypting the Image Layers using JWE public-key
echo "=== 6. Encrypting Image Layers ==="
skopeo copy --encryption-key jwe:"$KEYS_DIR/public-key.pem" oci:local-image:latest oci:local-image-encrypted:latest

# 8. Pushing Encrypted Image to Quay on OpenShift
echo "=== 7. Pushing Encrypted Image to Quay ==="
skopeo copy \
    --dest-tls-verify=false \
    oci:local-image-encrypted:latest \
    "docker://$REGISTRY_HOST/$TARGET_REPO:$TAG"

echo "========================================================================="
echo "Encrypted image successfully pushed to:"
echo "docker://$REGISTRY_HOST/$TARGET_REPO:$TAG"
echo "========================================================================="
echo ""

# 9. Auto-Inspecting and Validating Pushed JWE Manifest
echo "=== 8. Auto-Inspecting and Validating Pushed JWE Manifest ==="
echo "Fetching raw manifest from the registry..."
MANIFEST_RAW=$(skopeo inspect --tls-verify=false --raw "docker://$REGISTRY_HOST/$TARGET_REPO:$TAG")

echo "Manifest successfully retrieved! Running schema & encryption checks..."
echo ""

# Verify the presence of '+encrypted' in the layers
if echo "$MANIFEST_RAW" | grep -q "+encrypted"; then
    ENCRYPTION_CHECK="✔ PASSED"
else
    ENCRYPTION_CHECK="✘ FAILED"
fi

# Verify the presence of the JWE metadata key envelope
if echo "$MANIFEST_RAW" | grep -q "org.opencontainers.image.enc.keys.jwe"; then
    JWE_CHECK="✔ PASSED"
else
    JWE_CHECK="✘ FAILED"
fi

# Print Verification Summary Table
echo "========================================================================="
echo "                       JWE ENCRYPTION VALIDATION                         "
echo "========================================================================="
echo "Registry Endpoint:      $REGISTRY_HOST"
echo "Target Repository:      $TARGET_REPO:$TAG"
echo "Schema Version:         $(echo "$MANIFEST_RAW" | jq -r '.schemaVersion // "N/A"')"
echo "Manifest MediaType:     $(echo "$MANIFEST_RAW" | jq -r '.mediaType // "N/A"')"
echo "-------------------------------------------------------------------------"
echo "Encrypted Layer Check:  $ENCRYPTION_CHECK"
echo "JWE Key Envelope Check: $JWE_CHECK"
echo "========================================================================="
echo ""

# Iterate over layers and display their detailed encryption status
echo "Layers Details:"
echo "$MANIFEST_RAW" | jq -c '.layers[] // empty' | while read -r layer; do
    MEDIA_TYPE=$(echo "$layer" | jq -r '.mediaType')
    DIGEST=$(echo "$layer" | jq -r '.digest')
    SIZE=$(echo "$layer" | jq -r '.size')
    HAS_JWE=$(echo "$layer" | jq -r '.annotations."org.opencontainers.image.enc.keys.jwe" // empty')
    
    echo "  • Digest:     $DIGEST"
    echo "    Size:       $SIZE bytes"
    echo "    MediaType:  $MEDIA_TYPE"
    if [ -n "$HAS_JWE" ]; then
        echo "    JWE Keys:   ✔ Yes (asymmetric key envelope detected)"
        # Trim JWE key envelope for display preview
        PREVIEW_LEN=80
        PREVIEW_VAL="${HAS_JWE:0:$PREVIEW_LEN}"
        echo "    JWE Preview: ${PREVIEW_VAL}..."
    else
        echo "    JWE Keys:   No"
    fi
    echo ""
done

# 10. Round-Trip Pull and Decrypt Verification
echo "=== 9. Round-Trip Pull and Decrypt Verification ==="
echo "Pulling encrypted image from Quay and decrypting locally using private-key.pem..."

skopeo copy \
    --src-tls-verify=false \
    --decryption-key "$KEYS_DIR/private-key.pem" \
    "docker://$REGISTRY_HOST/$TARGET_REPO:$TAG" \
    oci:local-image-decrypted:latest

echo "Manifest successfully retrieved and decrypted!"
echo ""

DECRYPTED_RAW=$(skopeo inspect --raw oci:local-image-decrypted:latest)

# Check if any layer in the decrypted image is still encrypted
if echo "$DECRYPTED_RAW" | grep -q "+encrypted"; then
    echo "✘ FAILURE: Decrypted image still contains encrypted layers!"
    DECRYPTION_STATUS="✘ FAILED"
else
    echo "✔ SUCCESS: Decrypted image contains only standard unencrypted layers!"
    DECRYPTION_STATUS="✔ PASSED"
fi

# Print Final Consolidated Table
echo "========================================================================="
echo "                       FINAL CONSOLIDATED JWE REPORT                     "
echo "========================================================================="
echo "1. Registry Push & Storage:         ✔ SUCCESS"
echo "2. Encrypted Layer Check (+enc):    $ENCRYPTION_CHECK"
echo "3. JWE Key Envelope Check:          $JWE_CHECK"
echo "4. Dynamic Pull & Decrypt Check:    $DECRYPTION_STATUS"
echo "========================================================================="
echo ""

if [ "$ENCRYPTION_CHECK" = "✘ FAILED" ] || [ "$JWE_CHECK" = "✘ FAILED" ] || [ "$DECRYPTION_STATUS" = "✘ FAILED" ]; then
    echo "Error: Live JWE encryption/decryption round-trip validation failed." >&2
    exit 1
else
    echo "========================================================================="
    echo "✔ JWE ROUND-TRIP VERIFICATION SUCCESSFUL: IMAGE CAN BE SECURELY MOUNTED!"
    echo "========================================================================="
fi
