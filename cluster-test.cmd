@echo off
rem Double-click: runs cluster-test.ps1 in PowerShell 7 and keeps the window open
pwsh -NoExit -ExecutionPolicy Bypass -File "%~dp0cluster-test.ps1"
