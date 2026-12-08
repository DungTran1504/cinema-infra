#!/usr/bin/env bash
# Xóa cụm k3d "cinema".
set -euo pipefail
k3d cluster delete cinema
