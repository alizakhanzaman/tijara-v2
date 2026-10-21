@echo off
REM ============================================================
REM  Tijara - re-establish the phone <-> backend USB bridge.
REM  Run this whenever the phone reconnects and the app says
REM  "cannot reach the backend". Sets adb reverse for port 4000.
REM ============================================================
setlocal
set "ADB=C:\Users\hp\AppData\Local\Android\Sdk\platform-tools\adb.exe"

echo Reconnecting any offline device...
"%ADB%" reconnect offline >nul 2>&1

echo Waiting for the phone...
"%ADB%" wait-for-device

echo Setting reverse tcp:4000...
"%ADB%" reverse tcp:4000 tcp:4000

echo.
echo Current reverses:
"%ADB%" reverse --list
echo.
echo Done. You can retry the app now.
pause
