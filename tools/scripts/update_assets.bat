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

%PYTHON_BIN% "%REPO_ROOT%\tools\scripts\setup_assets.py" %*
set "EXIT_CODE=%ERRORLEVEL%"

popd

if not "%EXIT_CODE%"=="0" (
    echo ERROR: Asset setup failed with exit code %EXIT_CODE%. 1>&2
    exit /b %EXIT_CODE%
)

echo.
echo Asset setup complete!
exit /b 0
