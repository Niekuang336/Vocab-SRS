@echo off
chcp 65001 >nul
echo [Vocab SRS] Starting PC 1:1 Android Phone Preview at http://127.0.0.1:8688 ...
start "" "http://127.0.0.1:8688"
D:\py\python.exe -m http.server 8688 --bind 127.0.0.1 --directory "%~dp0build\web"
