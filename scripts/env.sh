# Keeps everything inside this project folder. Use: source scripts/env.sh
OCTO="${OCTO:-${${(%):-%x}:A:h:h}}"
export ANDROID_SDK_ROOT="$OCTO/.sdk" ANDROID_HOME="$OCTO/.sdk"
export ANDROID_USER_HOME="$OCTO/.android" ANDROID_EMULATOR_HOME="$OCTO/.android" ANDROID_AVD_HOME="$OCTO/.android/avd"
ADB="$OCTO/.sdk/platform-tools/adb"; EMU="$OCTO/.sdk/emulator/emulator"
