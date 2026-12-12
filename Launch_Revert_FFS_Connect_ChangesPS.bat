@echo off
setlocal
rem Created by Fletcher Salesky
rem Revert FFS Connect Changes Powershell Launcher (This version from 2026-12-12)

Title Revert FFS Connect Changes
rem fancy color
color 06
cls

rem Self elevate. fltmc only succeeds as admin. If not admin, relaunch this launcher with an admin prompt and close this window.
rem The relaunch is marked "elevated" so it is only ever attempted once.
set "FFS_LAUNCHER=%~f0"
set "FFS_ELEVATED=%~1"
fltmc >nul 2>&1
if errorlevel 1 if not "%FFS_ELEVATED%"=="elevated" (
    echo Requesting administrator privileges...
    Powershell -noprofile -command "try { Start-Process -FilePath $env:FFS_LAUNCHER -ArgumentList elevated -Verb RunAs -ErrorAction Stop } catch { exit 1 }"
    if errorlevel 1 (
        echo Administrator privileges were not granted. Revert FFS Connect Changes was not run.
        pause
    )
    exit /b
)

rem Launch Powershell Script
if not exist "%~dp0Revert_FFS_Connect_Changes.ps1" (
    echo Revert_FFS_Connect_Changes.ps1 was not found. It must be in the same directory as this launcher.
    pause
    exit /b 1
)
Powershell -noprofile -executionpolicy bypass -file "%~dp0Revert_FFS_Connect_Changes.ps1"
pause
