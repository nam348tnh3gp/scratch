# Notices

`app/src/main/java/com/tgfn/scratch/terminal/**`, `app/src/main/java/com/tgfn/scratch/view/**`,
`native/termux.c` and the text-selection drawables are taken from
[termux/termux-app](https://github.com/termux/termux-app) (`terminal-emulator` and `terminal-view`
libraries), which are derived from
[Terminal Emulator for Android](https://github.com/jackpal/Android-Terminal-Emulator) and are
released under the Apache License 2.0: <https://www.apache.org/licenses/LICENSE-2.0>.
Changes: package names moved to `com.tgfn.scratch.terminal` / `com.tgfn.scratch.view` (JNI symbol names updated in `native/termux.c`), and `R` now comes from `com.tgfn.scratch.R`.
