#!/usr/bin/env bash
# Installs a GitHub Actions self-hosted runner on the k3s server as a service.
# Usage (on the server, as ubuntu): bash ops/install-runner.sh <repo-url> <registration-token>
# The token comes from GitHub: Settings -> Actions -> Runners -> New self-hosted runner.
set -euo pipefail
REPO_URL=${1:?repo url}; TOKEN=${2:?registration token}
VER=2.321.0
mkdir -p ~/actions-runner && cd ~/actions-runner
if [ ! -f ./config.sh ]; then
  curl -fsSL -o runner.tgz "https://github.com/actions/runner/releases/download/v${VER}/actions-runner-linux-x64-${VER}.tar.gz"
  tar xzf runner.tgz && rm runner.tgz
fi
./config.sh --unattended --replace --url "$REPO_URL" --token "$TOKEN" \
  --name ci-s23067305-4160-k3s --labels k3s --work _work
sudo ./svc.sh install ubuntu
sudo ./svc.sh start
sudo ./svc.sh status --no-pager | head -5
