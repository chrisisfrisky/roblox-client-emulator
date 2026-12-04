@echo off
cd /d "%~dp0"
start "" pythonw dashboard\server.py --open
