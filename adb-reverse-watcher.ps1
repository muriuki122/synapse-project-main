param([string]$AdbPath)

# Keeps the USB tunnel alive for the whole dev session. Re-applies the rule
# every 3 seconds so replugging the phone (or adb restarting) never leaves
# the app unable to reach http://127.0.0.1:8000 on this PC.
while ($true) {
  & $AdbPath reverse tcp:8000 tcp:8000 2>$null | Out-Null
  Start-Sleep -Seconds 3
}