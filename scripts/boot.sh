#!/bin/zsh
# Starts Android and times how long it takes. Extra arguments go to the emulator.
# Keep the default Vulkan-to-Metal driver (kosmickrisp). DRIVER=moltenvk hides all Free Fire MAX menus (tested 2026-12-31).
source "${0:A:h}/env.sh"
[[ -n "$DRIVER" ]] && export ANDROID_EMU_VK_SELECT_ICD="$DRIVER"
start=$(date +%s)
nohup "$EMU" -avd octo -gpu host -no-metrics -no-snapshot "$@" > "$OCTO/logs/emulator.log" 2>&1 &!
pid=$!; echo $pid > "$OCTO/logs/emulator.pid"
while [[ "$("$ADB" -s emulator-5554 shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" != 1 ]]; do
  kill -0 $pid 2>/dev/null || { echo "emulator stopped early"; tail -30 "$OCTO/logs/emulator.log"; exit 1 }
  (( $(date +%s) - start > 300 )) && { echo "not booted after 300 s"; tail -30 "$OCTO/logs/emulator.log"; exit 1 }
  sleep 0.5
done
echo "booted in $(( $(date +%s) - start )) s (pid $pid)"
