# Where Octothumb keeps Android. Use: source scripts/env.sh
OCTO="${OCTOTHUMB_HOME:-$HOME/Library/Application Support/Octothumb}"
export ANDROID_SDK_ROOT="$OCTO/.sdk" ANDROID_HOME="$OCTO/.sdk"
export ANDROID_USER_HOME="$OCTO/.android" ANDROID_EMULATOR_HOME="$OCTO/.android" ANDROID_AVD_HOME="$OCTO/.android/avd"
ADB="$OCTO/.sdk/platform-tools/adb"; EMU="$OCTO/.sdk/emulator/emulator"
