#!/usr/bin/env bash
# Installs Docker, kubectl, Helm and kind on Linux.
# Supports Ubuntu/Debian and Amazon Linux (x86_64 and arm64).
# Usage: sudo ./install-k8s-tools.sh
set -euo pipefail

KIND_VERSION="${KIND_VERSION:-}"   # empty = latest release

log() { echo -e "\n==> $*"; }
die() { echo "ERROR: $*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

[[ $EUID -eq 0 ]] || die "Run with sudo: sudo $0"

case "$(uname -m)" in
  x86_64)        ARCH=amd64 ;;
  aarch64|arm64) ARCH=arm64 ;;
  *)             die "Unsupported architecture: $(uname -m)" ;;
esac

[[ -r /etc/os-release ]] || die "Cannot detect the OS"
. /etc/os-release

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cd "$TMP"

log "Installing prerequisites"
case "$ID" in
  ubuntu|debian)
    apt-get update -y
    apt-get install -y ca-certificates curl tar
    ;;
  amzn)
    # curl is already present (curl-minimal on AL2023)
    have curl || yum install -y curl
    yum install -y tar gzip
    ;;
  *) die "Unsupported OS: $ID" ;;
esac

# ---------- Docker ----------
if have docker; then
  log "Docker already installed, skipping"
else
  log "Installing Docker"
  if [[ $ID == amzn ]]; then
    if have dnf; then dnf install -y docker; else amazon-linux-extras install -y docker; fi
  else
    curl -fsSL https://get.docker.com -o get-docker.sh
    sh get-docker.sh
  fi
fi
systemctl enable --now docker

# Let the invoking user run docker without sudo
if [[ -n "${SUDO_USER:-}" && $SUDO_USER != root ]]; then
  usermod -aG docker "$SUDO_USER"
fi

# ---------- kubectl ----------
if have kubectl; then
  log "kubectl already installed, skipping"
else
  log "Installing kubectl"
  K8S_VERSION="$(curl -fsSL https://dl.k8s.io/release/stable.txt)"
  URL="https://dl.k8s.io/release/${K8S_VERSION}/bin/linux/${ARCH}/kubectl"
  curl -fsSLO "$URL"
  curl -fsSLO "$URL.sha256"
  echo "$(cat kubectl.sha256)  kubectl" | sha256sum --check
  install -m 0755 kubectl /usr/local/bin/kubectl
fi

# ---------- Helm ----------
if have helm || [[ -x /usr/local/bin/helm ]]; then
  log "Helm already installed, skipping"
else
  log "Installing Helm"
  curl -fsSL -o get_helm.sh https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3
  # PATH includes /usr/local/bin so the installer can verify the binary
  PATH="$PATH:/usr/local/bin" bash get_helm.sh
fi

# ---------- kind ----------
if have kind; then
  log "kind already installed, skipping"
else
  log "Installing kind"
  if [[ -z $KIND_VERSION ]]; then
    KIND_VERSION="$(curl -fsSL https://api.github.com/repos/kubernetes-sigs/kind/releases/latest \
      | grep '"tag_name"' | cut -d '"' -f 4)"
  fi
  [[ -n $KIND_VERSION ]] || die "Could not determine kind version; set KIND_VERSION"
  curl -fsSL -o kind "https://kind.sigs.k8s.io/dl/${KIND_VERSION}/kind-linux-${ARCH}"
  install -m 0755 kind /usr/local/bin/kind
fi

# ---------- Verify ----------
export PATH="$PATH:/usr/local/bin"
log "Installed versions"
docker --version
kubectl version --client
helm version --short
kind --version

log "Done. Log out and back in (or run 'newgrp docker') to use docker without sudo."