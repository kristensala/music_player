@echo off
setlocal
set "mode=%~1"
if not defined mode set "mode=debug"
if /i "%mode%"=="debug" (
    set "mode=debug"
    set "odin_flags=-debug -o:none"
) else if /i "%mode%"=="release" (
    set "mode=release"
    set "odin_flags=-o:speed -disable-assert"
) else (
    echo Usage: %~nx0 [debug^|release] >&2
    exit /b 2
)
if not "%~2"=="" (
    echo Usage: %~nx0 [debug^|release] >&2
    exit /b 2
)

pushd "%~dp0" || exit /b 1
call :build
set "result=%errorlevel%"
popd
exit /b %result%

:build
set "odin_root="
for /f "delims=" %%I in ('odin root') do set "odin_root=%%I"
if not exist "%odin_root%\vendor\sdl3\" (
    echo Odin with vendor:sdl3 must be available on PATH. >&2
    exit /b 1
)
if not exist "ogui\freetype\lib\windows\freetype.lib" (
    echo FreeType is missing. Run git submodule update --init. >&2
    exit /b 1
)

set "cmake=cmake.exe"
where cmake.exe >nul 2>&1
if errorlevel 1 (
    set "cmake="
    for /f "usebackq delims=" %%I in (`"%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" -products * -find Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe`) do if not defined cmake set "cmake=%%I"
    if not defined cmake (
        echo Install CMake and the Visual Studio C++ build tools with a Windows SDK. >&2
        exit /b 1
    )
)

echo Starting %mode% build
set "sdl_version=3.4.22"
set "sdl_source=build\windows\SDL-%sdl_version%"
set "sdl_build=build\windows\sdl-static-%sdl_version%"
set "vendor=build\windows\vendor"
if not exist "%sdl_source%\CMakeLists.txt" (
    git clone --depth 1 --branch release-%sdl_version% https://github.com/libsdl-org/SDL.git "%sdl_source%" || exit /b 1
)
"%cmake%" -S "%sdl_source%" -B "%sdl_build%" -A x64 ^
    -DSDL_SHARED=OFF -DSDL_STATIC=ON -DSDL_HIDAPI_LIBUSB=OFF ^
    -DSDL_TEST_LIBRARY=OFF -DSDL_TESTS=OFF -DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded || exit /b 1
"%cmake%" --build "%sdl_build%" --config Release --target SDL3-static --parallel || exit /b 1

rem Odin's SDL bindings name SDL3.lib. Stage only the bindings and the static archive.
robocopy "%odin_root%\vendor\sdl3" "%vendor%\sdl3" *.odin /R:0 /W:0 /NJH /NJS /NFL /NDL /NP >nul
if errorlevel 8 exit /b 1
copy /y "%sdl_build%\Release\SDL3-static.lib" "%vendor%\sdl3\SDL3.lib" >nul || exit /b 1
for %%P in (OpenGL miniaudio stb vulkan x11) do (
    robocopy "%odin_root%\vendor\%%P" "%vendor%\%%P" /E /R:0 /W:0 /NJH /NJS /NFL /NDL /NP >nul
    if errorlevel 8 exit /b 1
)

rem Win32 dependencies of static SDL, plus the search path for OGUI's FreeType archive.
set "sdl_system_libs=kernel32.lib user32.lib gdi32.lib winmm.lib imm32.lib ole32.lib oleaut32.lib version.lib uuid.lib advapi32.lib setupapi.lib shell32.lib dinput8.lib"
set "output=build\%mode%\music_player2.exe"
if not exist "build\%mode%\" mkdir "build\%mode%" || exit /b 1
odin build . -target:windows_amd64 -subsystem:windows -show-timings %odin_flags% "-collection:vendor=%vendor%" "-extra-linker-flags:/LIBPATH:ogui/freetype/lib/windows %sdl_system_libs%" "-out:%output%" || exit /b 1
echo Built %output%
exit /b 0
