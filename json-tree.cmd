@echo off
setlocal

set "ROOT=%~dp0"
set "LOCAL_ZIG=%ROOT%zig.exe"
set "APP=%ROOT%json-tree.exe"
set "SOURCE=%ROOT%main.zig"
set "GLOBAL_CACHE=%ROOT%.zig-global-cache"
set "LOCAL_CACHE=%ROOT%.zig-cache"

for /f "tokens=2 delims=:" %%A in ('chcp') do set "OLD_CODEPAGE=%%A"
set "OLD_CODEPAGE=%OLD_CODEPAGE: =%"
chcp 65001 >nul

if exist "%LOCAL_ZIG%" (
    set "ZIG=%LOCAL_ZIG%"
) else (
    where zig >nul 2>nul
    if errorlevel 1 (
        echo error: Zig was not found. Put zig.exe next to this script or install Zig and add it to PATH. 1>&2
        call :restore_codepage
        exit /b 1
    )
    set "ZIG=zig"
)

if not exist "%APP%" (
    pushd "%ROOT%" >nul
    "%ZIG%" build-exe "%SOURCE%" -O ReleaseFast --name json-tree --global-cache-dir "%GLOBAL_CACHE%" --cache-dir "%LOCAL_CACHE%"
    set "BUILD_EXIT=%errorlevel%"
    popd >nul
    if not "%BUILD_EXIT%"=="0" (
        call :restore_codepage
        exit /b %BUILD_EXIT%
    )
)

"%APP%" %*
set "EXIT_CODE=%errorlevel%"
call :restore_codepage
exit /b %EXIT_CODE%

:restore_codepage
if defined OLD_CODEPAGE chcp %OLD_CODEPAGE% >nul
exit /b 0
