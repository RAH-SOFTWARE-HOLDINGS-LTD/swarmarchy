#!/bin/bash

# Ask for the idle lock service by name: swarmarchy-nightlight-sleep.service runs a
# swayidle too, so a process check would find that one when idle locking is off.
state=$(systemctl --user is-active swayidle.service)

if [[ $state == "active" || $state == "activating" ]]; then
  echo '{"text": ""}'
else
  echo '{"text": "󱫖", "tooltip": "Idle lock disabled", "class": "active"}'
fi
