# Injected into every CMake-built dependency (CMAKE_PROJECT_INCLUDE) when
# DEP_REPRODUCIBLE_PATHS is ON: rewrites the build machine's checkout path in
# __FILE__ strings and debug info so it is not embedded in release binaries.
if (PRINTBOT_PATH_MAP_ROOT AND NOT PRINTBOT_PATH_MAP_APPLIED)
    set(PRINTBOT_PATH_MAP_APPLIED ON)
    if (MSVC)
        # Forward slashes: cl.exe matches them against backslash paths, and some
        # deps (OCCT) copy CMAKE_<LANG>_FLAGS into their installed config files,
        # where backslashes become invalid CMake escapes ("\b").
        file(TO_CMAKE_PATH "${PRINTBOT_PATH_MAP_ROOT}/" _pb_root)
        string(APPEND CMAKE_C_FLAGS " /d1trimfile:${_pb_root}")
        string(APPEND CMAKE_CXX_FLAGS " /d1trimfile:${_pb_root}")
        foreach (_kind EXE SHARED MODULE)
            string(APPEND CMAKE_${_kind}_LINKER_FLAGS " /PDBALTPATH:%_PDB%")
        endforeach ()
    else ()
        string(APPEND CMAKE_C_FLAGS " -ffile-prefix-map=${PRINTBOT_PATH_MAP_ROOT}=.")
        string(APPEND CMAKE_CXX_FLAGS " -ffile-prefix-map=${PRINTBOT_PATH_MAP_ROOT}=.")
    endif ()
endif ()
