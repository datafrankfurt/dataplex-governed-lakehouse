#!/usr/bin/env bash
# Install Terraform into ~/bin (no sudo). Works in Cloud Shell, where ~/bin
# survives restarts and is on the PATH.
set -euo pipefail
VERSION="${TF_VERSION:-1.9.8}"
ARCH="$(uname -m)"; case "$ARCH" in x86_64) ARCH=amd64 ;; aarch64|arm64) ARCH=arm64 ;; esac
OS="$(uname -s | tr '[:upper:]' '[:lower:]')"
TMP="$(mktemp -d)"
curl -fsSL -o "$TMP/tf.zip" "https://releases.hashicorp.com/terraform/${VERSION}/terraform_${VERSION}_${OS}_${ARCH}.zip"
mkdir -p "$HOME/bin"
unzip -o -q "$TMP/tf.zip" terraform -d "$HOME/bin"
rm -rf "$TMP"
echo "Installed: $("$HOME/bin/terraform" version | head -1) in ~/bin"
case ":$PATH:" in *":$HOME/bin:"*) ;; *) echo 'Run: export PATH="$HOME/bin:$PATH"' ;; esac
