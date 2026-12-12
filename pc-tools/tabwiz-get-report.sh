#!/bin/bash
# TabWizDE, on the PC: collect the report from the running tablet over ssh and bring it here.
#   bash tabwiz-get-report.sh [user@host]      (default goya@goya; the tablet's password is asked for sudo)
# Result: ~/tabwiz-tablet-report.txt
set -e
H=${1:-goya@goya}
D=$(dirname "$(readlink -f "$0")")
S=$D/tabwiz-tablet-report.sh; [ -f "$S" ] || S=$D/goya-desktop/tools/tabwiz-tablet-report.sh
scp -q "$S" "$H:/tmp/tabwiz-tablet-report.sh"
ssh -t "$H" "sudo bash /tmp/tabwiz-tablet-report.sh"
scp -q "$H:tabwiz-tablet-report.txt" "$HOME/tabwiz-tablet-report.txt"
echo "here: $HOME/tabwiz-tablet-report.txt  - send it"
