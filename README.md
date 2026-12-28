# Music Player v2

**This is a rewrite with SDL3 and OpenGL using my own wrapper "OGUI"**

![DEMO](/assets/demo.png)

# Libraries
* SDL3 & OpenGL
* ogui (SDL3 & OpenGL wrapper) (https://github.com/kristensala/ogui)
* miniaudio (https://github.com/mackron/miniaudio)
* FreeType (https://freetype.org/)
  * Odin bindings from: https://github.com/englerj/odin-freetype
* Some stbi libraries (https://github.com/nothings/stb)

## Windows x64 build

Install Odin and Git on `PATH`, plus Visual Studio C++ build tools, a Windows SDK,
and CMake. The script can use the CMake bundled with Visual Studio.

The player needs the OGUI API from commit `21bd62e`. An older OGUI checkout
will fail to compile.

```bat
build.bat
build.bat release
```

The script downloads SDL3 on the first build and caches it under `build\windows`.
It links SDL3 and OGUI's bundled FreeType archive into
`build\debug\music_player2.exe` or `build\release\music_player2.exe`. Neither
executable needs `SDL3.dll` or `freetype.dll`. Include the applicable dependency
license notices when redistributing the executable.
