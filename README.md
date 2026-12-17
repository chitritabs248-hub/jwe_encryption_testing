<h1 style="color: #c91111; font-weight: bold; border-bottom: 2px solid #c91111; padding-bottom: 8px;">Red Hat Quay JWE Cryptographic Container Verification</h1>

This directory contains the automated end-to-end cryptographic verification test for JSON Web Encryption (JWE) container images pushed to and pulled from **Red Hat Quay** (supported on Quay 3.8+ and 5.0).

---

<h2 style="color: #3b82d4; font-weight: bold; border-bottom: 1px solid #e5e7eb; padding-bottom: 4px;">1. OVERVIEW</h2>

JSON Web Encryption (JWE) is an open standard that allows container image filesystem layers to be fully encrypted *before* they are pushed to a container registry. 

This guarantees:
1. **Zero-Knowledge Storage**: Even the registry administrator cannot read the contents of your image.
2. **Secure Layer Handling**: Only authorized container runtimes possessing the corresponding private key can pull and decrypt the layers to spin up the application.

This script (`verify-jwe-encryption.sh`) acts as a full integration test. It generates keys, pulls a reference image, encrypts its layers, uploads it, validates the storage schema directly from the registry APIs, pulls the image back, and decrypts it on-the-fly to assert full cryptographic integrity.

---

<h2 style="color: #3b82d4; font-weight: bold; border-bottom: 1px solid #e5e7eb; padding-bottom: 4px;">2. PREREQUISITES</h2>

The script automatically detects your operating system and installs missing packages, but you can also pre-install them manually:
*   **Skopeo (v1.13.0+)**: For registry copy, push, pull, and encryption operations.
*   **Openssl**: For asymmetric RSA 2048-bit keypair generation.
*   **Jq**: For parsing raw JSON manifests returned by the registry APIs.

On macOS (via Homebrew):
```bash
brew install skopeo openssl jq
```

On RHEL / Fedora / CentOS:
```bash
sudo dnf install -y skopeo openssl jq
```

On Ubuntu / Debian:
```bash
sudo apt-get update && sudo apt-get install -y skopeo openssl jq
```

---

<h2 style="color: #3b82d4; font-weight: bold; border-bottom: 1px solid #e5e7eb; padding-bottom: 4px;">3. USAGE GUIDE</h2>

<h3 style="color: #7c5cd8; font-weight: bold;">A. Interactive Wizard Mode (Developer-Friendly)</h3>

If you are running the test manually, simply execute the script in your terminal. An interactive command-line wizard will guide you step-by-step:

```bash
chmod +x ./verify-jwe-encryption.sh
./verify-jwe-encryption.sh
```

**No specifications? No problem!** 
If you do not have custom values, simply press **`[Enter]`** for every prompt to use the safe, preloaded defaults:
1. **Quay Base URL**: Defaults to the active wildcard OpenShift route.
2. **Username**: Defaults to `quay`.
3. **Password**: Defaults to `password` (keystrokes are masked silently during entry).
4. **Source Image**: Defaults to `quay.io/quay/busybox:latest` (less than 1 MB, completes in under 20 seconds).
5. **Target Repo**: Auto-computes to `quay/encryptedrepo/busybox`.

---

<h3 style="color: #7c5cd8; font-weight: bold;">B. Fully Automated Mode (CI/CD / Non-Interactive)</h3>

To drop this test into automated harnesses (like PyTest, Jenkins, Tekton, GitHub Actions, or GitLab CI), export the environment variables beforehand. The script will automatically detect them, bypass TTY prompts, and execute unattended:

```bash
# Define credentials and target parameters
export PLAYWRIGHT_BASE_URL="https://example-registry-quay-openshift-operators.apps.quayautomation.163-107-88-48.nip.io"
export QUAY_ADMIN_USERNAME="quay"
export QUAY_ADMIN_PASSWORD="password"

# [Optional] Define a custom image and tag to test with
export UPSTREAM_IMAGE="registry.access.redhat.com/ubi9/ubi-minimal:latest"

# Run the automated test
./verify-jwe-encryption.sh
```

---

<h2 style="color: #3b82d4; font-weight: bold; border-bottom: 1px solid #e5e7eb; padding-bottom: 4px;">4. SUPPORTED ENVIRONMENT VARIABLES</h2>

* **Variable Name**: `PLAYWRIGHT_BASE_URL`
  * **Description**: The full HTTP/S URL of your Quay web registry endpoint
  * **Default Fallback Value**: `https://example-registry-quay-openshift-operators.apps.quayautomation.163-107-88-48.nip.io`

* **Variable Name**: `QUAY_ADMIN_USERNAME`
  * **Description**: Administrator or superuser username for registry sign-in
  * **Default Fallback Value**: `quay`

* **Variable Name**: `QUAY_ADMIN_PASSWORD`
  * **Description**: Password for the designated admin account
  * **Default Fallback Value**: `password`

* **Variable Name**: `UPSTREAM_IMAGE`
  * **Description**: The clean container image to pull, encrypt, and use as reference
  * **Default Fallback Value**: `quay.io/quay/busybox:latest`

* **Variable Name**: `TARGET_REPO`
  * **Description**: Path inside Quay where the encrypted image will be pushed
  * **Default Fallback Value**: `quay/encryptedrepo/[upstream_image_name]`

---

<h2 style="color: #3b82d4; font-weight: bold; border-bottom: 1px solid #e5e7eb; padding-bottom: 4px;">5. PERSISTENT WORKSPACE KEY LOCATION</h2>

The cryptographic keys used during encryption and decryption are saved persistently inside your active workspace under:
* **`jwe-keys/private-key.pem`**: Keep this safe. It is used to pull and decrypt the image layers on-the-fly.
* **`jwe-keys/public-key.pem`**: The public key used to encrypt the layers before pushing.

---

<h2 style="color: #3b82d4; font-weight: bold; border-bottom: 1px solid #e5e7eb; padding-bottom: 4px;">6. HOW THE CRYPTOGRAPHIC VERIFICATION WORKS</h2>

The script executes the following 10-step sequence:
1. **Detect & Install Host Tools**: Validates that `skopeo`, `openssl`, and `jq` are present on the host system, auto-installing if missing.
2. **Validate OpenShift Connection**: Checks if you are securely authenticated to the OpenShift API server.
3. **Secure Quay Login**: Authenticates with your Quay registry via `skopeo login`.
4. **Keypair Generation**: Creates a public/private RSA 2048-bit keypair inside the `./jwe-keys/` workspace directory.
5. **Pull Image**: Downloads your designated unencrypted upstream reference image into a clean local OCI layout.
6. **Encrypt Layers**: Encrypts the container's filesystem layers using JWE asymmetric encryption via the generated public key.
7. **Registry Push**: Uploads the JWE-encrypted container layers and annotations metadata to Quay.
8. **Direct Manifest Audit**:
   * **`Encrypted Layer Check`**: Confirms that filesystem media types in the manifest contain the standard `+encrypted` extension.
   * **`JWE Key Envelope Check`**: Asserts that annotations contain the standardized `org.opencontainers.image.enc.keys.jwe` Base64 envelope descriptor containing your RSA key details.
9. **Reverse Pull & Decrypt Audit**: Pulls the image back from Quay and decrypts it on-the-fly using `private-key.pem`.
10. **Layer Clean Layout Check**: Asserts that the decrypted layers unpack cleanly, contain only standard unencrypted structures, and returns exit code 0 on absolute verification success.

---

<h2 style="color: #3b82d4; font-weight: bold; border-bottom: 1px solid #e5e7eb; padding-bottom: 4px;">7. LICENSE</h2>

This test automation utility is licensed under the Apache License 2.0.
