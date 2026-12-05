# Runs the dev app on a phone with hot reload.
#
#   cd D:\Projects\OptiBook\app
#   .\tool\dev.ps1 192.168.29.184:41137            # app already installed: start it and attach
#   .\tool\dev.ps1 192.168.29.184:41137 -Install   # build and install first (after changes under
#                                                  # android/, new packages, or a fresh phone)
#   .\tool\dev.ps1 192.168.29.184:41137 -StartOnly # start the app only, then attach from VS Code
#                                                  # (Run and Debug, "OptiBook (dev, attach)", F5)
#
# Why not plain `flutter run`: vivo phones hide web addresses in the system log, so
# `flutter run` never sees the app's debug address and waits forever (r/R do nothing).
# Instead the app is started on a fixed debug port (8181) and Flutter attaches to it.
param(
    [Parameter(Mandatory = $true)][string]$Device,
    [switch]$Install,
    [switch]$StartOnly
)

$ErrorActionPreference = 'Stop'
$app = 'com.optibook.optibook.dev'
$port = 8181
Set-Location (Split-Path $PSScriptRoot -Parent)

adb connect $Device | Out-Host

if ($Install) {
    flutter build apk --debug --flavor dev --dart-define-from-file=app_check.dev.json
    if ($LASTEXITCODE -ne 0) { throw 'Build failed' }
    adb -s $Device install -r build\app\outputs\flutter-apk\app-dev-debug.apk
    if ($LASTEXITCODE -ne 0) { throw 'Install failed' }
}

# Start (or restart) the app with its debug service on a fixed port and no secret token.
adb -s $Device shell am force-stop $app
adb -s $Device shell am start -n "$app/com.optibook.optibook.MainActivity" --ei vm-service-port $port --ez disable-service-auth-codes true | Out-Null
Start-Sleep -Seconds 5
adb -s $Device forward "tcp:$port" "tcp:$port" | Out-Null

if ($StartOnly) {
    Write-Host "`nApp started. In VS Code: Run and Debug, pick 'OptiBook (dev, attach)', press F5. Saving a .dart file hot-reloads."
    return
}

Write-Host "`nAttaching. When 'Flutter run key commands' appears: r = hot reload, R = hot restart, q = quit.`n"
flutter attach -d $Device --debug-url "http://127.0.0.1:$port/" --app-id $app --dart-define-from-file=app_check.dev.json
