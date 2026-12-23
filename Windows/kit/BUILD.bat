@echo off
rem Rebuilds Tweakaroo.exe from the Source folder (you only need this after changing the source).
rem Needs the free .NET 9 SDK: https://dotnet.microsoft.com/download/dotnet/9.0
cd /d "%~dp0"
where dotnet >nul 2>nul
if errorlevel 1 (
  echo The .NET 9 SDK isn't installed. Get it from https://dotnet.microsoft.com/download/dotnet/9.0
  pause
  exit /b 1
)
dotnet publish "Source\Tweakaroo.csproj" -c Release -o "build-output"
if errorlevel 1 (
  echo.
  echo Build failed. The messages above say why.
  pause
  exit /b 1
)
copy /Y "build-output\Tweakaroo.exe" "Tweakaroo.exe" >nul
echo.
echo Done! Tweakaroo.exe is in this folder.
pause
