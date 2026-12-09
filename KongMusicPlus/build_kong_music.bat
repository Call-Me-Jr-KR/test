@echo off
chcp 65001 >nul
echo ====================================================
echo   KONG_MUSIC IPA Builder (Inject KongMusicPlus.dylib)
echo ====================================================
python "%~dp0inject_kong_music.py" %*
echo.
pause
