# Release builds

Release artifacts must not contain anything that identifies the machine or person that
built them: no home/profile paths, user names, host names, local IPs, or printer details.

## How the builds achieve that
1. **Neutral build root.** `build_linux.sh`, `build_mac.sh` and `build_win.ps1` copy the
   working tree to a neutral directory (`/var/tmp/pb`, `/private/var/tmp/pb`, `C:\b\pb`) and
   build everything there, deps included. Strings that tools embed verbatim (OpenCV build
   summary, FFmpeg configure line, compiler flags) can then only contain that neutral path.
2. **Path maps.** Dependencies are built with `-DDEP_REPRODUCIBLE_PATHS=ON`, which injects
   `deps/cmake/PrintBotPathMap.cmake` into every CMake dependency
   (`-ffile-prefix-map=<root>=.`, or `/d1trimfile:<root>\` and `/PDBALTPATH:%_PDB%` on MSVC)
   and passes the same flags to the autotools/Configure-based ones (GMP, MPFR, OpenSSL,
   FFmpeg). The app and the network plugin use `-DPRINTBOT_REPRODUCIBLE_PATHS=ON`.
3. **No build-tree config strings.** OpenSSL's `OPENSSLDIR` is set to the platform default
   (`/etc/ssl`, `C:/Program Files/Common Files/SSL`), OpenCV skips build-python detection.
4. **Packaging.** Binaries are stripped, `.comment` sections and absolute rpaths removed, PDBs
   are not shipped. Third-party *prebuilt* DLLs (Windows FFmpeg) are cleaned with
   `scrub_paths.py`, which overwrites absolute source prefixes in place with `./././`.
5. **Check.** `check_artifact_privacy.sh <artifact>...` scans every file of an AppImage / zip
   (ASCII and UTF-16 strings) and fails on any hit. Generic patterns are built in; personal
   ones (names, machine names, printer serials, access codes) go in
   `tools/release/privacy_patterns.local` (gitignored, one regex per line) or in
   `PRIVACY_PATTERNS`. Never commit personal patterns.

## Scripts
| Script | Purpose |
|---|---|
| `build_linux.sh` | deps + app + AppImage + privacy check (Linux x86_64) |
| `build_mac.sh` | deps + app + zipped `PrintBot.app` + privacy check (macOS arm64) |
| `build_win.ps1` | deps + app + portable zip (Windows x64); run the check on the zip afterwards |
| `package_*.sh/.ps1` | packaging step used by the build scripts |
| `check_artifact_privacy.sh` | privacy scan of artifacts |
| `scrub_paths.py` | same-length path neutraliser for prebuilt third-party binaries |
