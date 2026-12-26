#!/usr/bin/env bash
# Starts an emulator on GitHub's Linux machine and waits until it is up.
#
#   start-emulator.sh [API level, 36 without one]
set -euo pipefail
image="system-images;android-${1:-36};google_apis;x86_64"

echo 'KERNEL=="kvm", GROUP="kvm", MODE="0666", OPTIONS+="static_node=kvm"' | sudo tee /etc/udev/rules.d/99-kvm.rules
sudo udevadm control --reload-rules
sudo udevadm trigger --name-match=kvm
tools="$ANDROID_HOME/cmdline-tools/latest/bin"
(yes || true) | "$tools/sdkmanager" emulator platform-tools "$image" > /dev/null
# Both tools must look in the same place; avdmanager follows XDG_CONFIG_HOME, the emulator does not.
export ANDROID_AVD_HOME="$HOME/.android/avd"
mkdir -p "$ANDROID_AVD_HOME"
echo no | "$tools/avdmanager" create avd -n test -k "$image" -d pixel_6
echo "$ANDROID_HOME/platform-tools" >> "$GITHUB_PATH"
nohup "$ANDROID_HOME/emulator/emulator" -avd test -no-window -no-audio -no-boot-anim -no-snapshot \
  -gpu swiftshader_indirect -memory 4096 > /tmp/emulator.log 2>&1 &
emulator=$!
for _ in $(seq 150); do
  kill -0 "$emulator" 2> /dev/null || break
  booted=$("$ANDROID_HOME/platform-tools/adb" shell getprop sys.boot_completed 2> /dev/null || true)
  if [ "$booted" = 1 ]; then
    # A slow machine makes Android ask whether to close its own System UI, over
    # whatever the test wants to see.
    "$ANDROID_HOME/platform-tools/adb" shell settings put global hide_error_dialogs 1
    exit 0
  fi
  sleep 2
done
tail -50 /tmp/emulator.log
exit 1
