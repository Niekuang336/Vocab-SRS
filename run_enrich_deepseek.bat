@echo off
chcp 65001 >nul
pushd "%~dp0"

echo ==================================================
echo   DeepSeek CET-6 Vocab Enricher
echo ==================================================
echo.

if not "%DEEPSEEK_API_KEY%"=="" goto HAVE_KEY
set /p DEEPSEEK_API_KEY=Please paste your DeepSeek API Key and press Enter: 

:HAVE_KEY
if "%DEEPSEEK_API_KEY%"=="" (
    echo [Error] API Key is empty. Exiting.
    pause
    exit /b 1
)

echo.
echo Select mode:
echo   [1] Test run - first 50 words
echo   [2] Full run - all 3000 words, 12 workers
echo.
set "MODE=1"
set /p MODE=Enter 1 or 2 [default 1]: 

if "%MODE%"=="2" goto RUN_FULL

echo.
echo Running test enrichment - 50 words...
python enrich_vocab_deepseek.py --limit 50
goto END

:RUN_FULL
echo.
echo Running full enrichment - 3000 words...
python enrich_vocab_deepseek.py --workers 12

:END
echo.
echo Finished. Press any key to close.
popd
pause
