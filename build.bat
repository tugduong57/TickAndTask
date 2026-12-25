@echo off
rem Tick and Task: build the Android APK and/or the Windows app.
rem Double-click this file, or run it from the repository root.
rem Finished files go to the "ban-build" folder next to this file.
setlocal EnableExtensions
chcp 65001 >nul
cd /d "%~dp0"

set "OUT=%~dp0ban-build"
set "APK_SRC=build\app\outputs\flutter-apk\app-arm64-v8a-release.apk"
set "EXE_SRC=build\windows\x64\runner\Release"

echo.
echo ==============================================
echo   Tick and Task - Build
echo ==============================================
echo.

where flutter >nul 2>nul
if errorlevel 1 (
    echo [LOI] Khong tim thay lenh flutter. Hay cai Flutter 3.50.0+ va them vao PATH.
    goto :end
)

rem Google sign-in needs the OAuth client ids at build time.
set "DEFINE="
if exist "config\oauth.json" (
    set "DEFINE=--dart-define-from-file=config/oauth.json"
    echo Dung cau hinh Google: config\oauth.json
) else (
    echo [CANH BAO] Khong co config\oauth.json: app van chay offline day du nhung KHONG dang nhap Google duoc.
    echo            Xem config\oauth.example.json va docs\GOOGLE_SYNC_SETUP.md.
)
echo.

echo Chon viec can lam:
echo   1. Build APK  (Android arm64-v8a, cai len dien thoai)
echo   2. Build EXE  (Windows x64)
echo   3. Build ca 2
echo   0. Thoat
echo.
choice /c 1230 /n /m "Nhap 1, 2, 3 hoac 0: "
set "PICK=%errorlevel%"
if not "%PICK%"=="1" if not "%PICK%"=="2" if not "%PICK%"=="3" goto :quit

if not exist "%OUT%" mkdir "%OUT%"

echo.
echo === Lay thu vien (flutter pub get) ===
call flutter pub get
if errorlevel 1 goto :failed

if "%PICK%"=="1" call :apk
if "%PICK%"=="2" call :exe
if "%PICK%"=="3" (
    call :apk
    if not errorlevel 1 call :exe
)
if errorlevel 1 goto :failed

echo.
echo ==============================================
echo   XONG. File nam trong thu muc:
echo   %OUT%
if exist "%OUT%\TickAndTask.apk" echo     - TickAndTask.apk        : chep sang dien thoai roi mo de cai
if exist "%OUT%\TickAndTask-Windows\tick_and_task.exe" echo     - TickAndTask-Windows\tick_and_task.exe : chay tren Windows
echo ==============================================
explorer "%OUT%"
goto :end

rem ---------------------------------------------------------------- APK
:apk
echo.
echo === Build APK (Android, arm64-v8a) ===
call flutter build apk --release --split-per-abi --target-platform android-arm64 %DEFINE%
if errorlevel 1 exit /b 1
if not exist "%APK_SRC%" (
    echo [LOI] Khong thay file %APK_SRC%
    exit /b 1
)
copy /y "%APK_SRC%" "%OUT%\TickAndTask.apk" >nul
echo Da chep: %OUT%\TickAndTask.apk
exit /b 0

rem ---------------------------------------------------------------- EXE
:exe
echo.
echo === Build EXE (Windows) ===
call flutter build windows --release %DEFINE%
if errorlevel 1 exit /b 1
if not exist "%EXE_SRC%\tick_and_task.exe" (
    echo [LOI] Khong thay file %EXE_SRC%\tick_and_task.exe
    exit /b 1
)
rem The exe needs the DLLs and the data folder beside it: copy all of it.
robocopy "%EXE_SRC%" "%OUT%\TickAndTask-Windows" /MIR /NFL /NDL /NJH /NJS /NP >nul
if errorlevel 8 (
    echo [LOI] Chep ban Windows that bai.
    exit /b 1
)
echo Da chep: %OUT%\TickAndTask-Windows\tick_and_task.exe
exit /b 0

:failed
echo.
echo [LOI] Build that bai. Xem thong bao phia tren.

:end
echo.
pause

:quit
endlocal
