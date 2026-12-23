#!/bin/bash
# Cross-builds the Windows Tweakaroo.exe on a Mac (self-contained, x64).
# NEVER TESTED ON A REAL PC: the exe this makes has only ever been built, never run on Windows.
# The .NET 9 SDK goes into ./tools the first time (downloaded from Microsoft's dot.net address);
# nothing is installed system-wide. To use an SDK you already have, set DOTNET to its "dotnet" program.
#   ./build.sh       build publish/Tweakaroo.exe
#   ./build.sh kit   build, then lay out the folder to carry to a PC: "publish/Tweakaroo (Windows)"
set -euo pipefail
cd "$(dirname "$0")"
export DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1
if [ -z "${DOTNET:-}" ]; then
    DOTNET=tools/dotnet/dotnet
    if [ ! -x "$DOTNET" ]; then
        mkdir -p tools
        curl -sSL -o tools/dotnet-install.sh https://dot.net/v1/dotnet-install.sh
        bash tools/dotnet-install.sh --channel 9.0 --install-dir tools/dotnet
    fi
fi

"$DOTNET" publish src/Tweakaroo.csproj -c Release -o publish
echo "Built publish/Tweakaroo.exe (never tested on a real PC)"

if [ "${1:-}" = "kit" ]; then
    D="publish/Tweakaroo (Windows)"
    mkdir -p "$D/Source"
    cp publish/Tweakaroo.exe kit/README.txt kit/BUILD.bat "$D/"
    rsync -a --delete --exclude bin --exclude obj src/ "$D/Source/"
    echo "Laid out $D"
fi
