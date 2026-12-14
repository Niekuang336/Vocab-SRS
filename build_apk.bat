@echo off
chcp 65001 >nul
echo [Vocab SRS] Mapping workspace to temporary ASCII drive V: to avoid Flutter Windows gen_snapshot non-ASCII path bug...
subst V: "%~dp0."
if errorlevel 1 (
    echo Failed to map drive V:, trying W:...
    subst W: "%~dp0."
    pushd W:\
    call flutter pub get --offline --suppress-analytics
    call flutter build apk --release --suppress-analytics --no-pub
    popd
    subst W: /D
    goto :done
)
pushd V:\
call flutter pub get --offline --suppress-analytics
call flutter build apk --release --suppress-analytics --no-pub
popd
subst V: /D

:done
call flutter pub get --offline --suppress-analytics >nul 2>&1
echo.
echo [Vocab SRS] APK output path: "%~dp0build\app\outputs\flutter-apk\app-release.apk"
