#!/bin/sh
# Sync against the real myGym API, run here on a scratch data folder (scripts/it-server.sh): GymKit's
# SyncLiveServerTests play the phone and the web against each other (docs/PLAN.md M4). Nothing touches the real server.
#   scripts/sync-it.sh            (MYGYM_REPO defaults to ~/Projects/myGym)
set -eu
cd "$(dirname "$0")/.."
. scripts/it-server.sh
trap it_server_stop EXIT
it_server_start
cd GymKit && MYGYM_IT_CODE=$(it_pair_code) swift test --filter SyncLiveServerTests
