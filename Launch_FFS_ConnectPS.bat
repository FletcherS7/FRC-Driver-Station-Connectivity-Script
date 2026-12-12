@echo off
setlocal
rem Created by Fletcher Salesky
rem FFS Connect Powershell Launcher (This version from 2026-12-12)
rem Launcher for a PowerShell script that performs the most common fixes for Driver Station communication issues to the FIRST Robotics Competition Field Management System Field Network.
rem Learn more about this script, get updates, and contribute at https://driverstation.dev

rem FRC FMS Station Connect to The Field
Title FFS Connect to The Field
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
        echo Administrator privileges were not granted. FFS Connect was not run.
        pause
    )
    exit /b
)

rem Launch Powershell Script
if not exist "%~dp0FFS_Connect.ps1" (
    echo FFS_Connect.ps1 was not found. It must be in the same directory as this launcher.
    pause
    exit /b 1
)
Powershell -noprofile -executionpolicy bypass -file "%~dp0FFS_Connect.ps1"
pause
