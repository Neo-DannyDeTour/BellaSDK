@echo off
setlocal

set "SCRIPT_DIR=%~dp0"
for %%I in ("%SCRIPT_DIR%..\..") do set "REPO_ROOT=%%~fI"

pushd "%REPO_ROOT%" || exit /b 1

where python >nul 2>&1
if %ERRORLEVEL% EQU 0 (
    set "PYTHON_BIN=python"
) else (
    where py >nul 2>&1
    if %ERRORLEVEL% EQU 0 (
        set "PYTHON_BIN=py -3"
    ) else (
        echo ERROR: Python 3 is required to run BellaSDK asset setup. 1>&2
        popd
        exit /b 1
    )
)

set "ASSET_MODE=stubs"
set "LFS_ONLY=0"
call :detect_mode %*

%PYTHON_BIN% "%REPO_ROOT%\tools\scripts\setup_assets.py" %*
set "EXIT_CODE=%ERRORLEVEL%"

popd

if not "%EXIT_CODE%"=="0" (
    echo ERROR: Asset setup failed with exit code %EXIT_CODE%. 1>&2
    exit /b %EXIT_CODE%
)

echo.
if /i "%ASSET_MODE%"=="stubs" (
    echo Asset setup complete (stubs mode^).
) else if /i "%ASSET_MODE%"=="reset" (
    echo Asset reset complete.
) else if /i "%ASSET_MODE%"=="full" (
    if "%LFS_ONLY%"=="1" (
        echo Git LFS asset sync complete (LFS-only mode^).
    ) else (
        echo Full asset setup complete.
    )
) else (
    echo Asset setup complete.
)
exit /b 0

:detect_mode
if "%~1"=="" exit /b 0
if /i "%~1"=="--mode" (
    if not "%~2"=="" (
        set "ASSET_MODE=%~2"
        shift
    )
) else if /i "%~1"=="--lfs-only" (
    set "LFS_ONLY=1"
)
shift
goto :detect_mode
