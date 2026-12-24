/* Copyright 2026 Hopline Private Limited
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * Links against @sdl3 and prints the SDL version it runs with. Fails to compile with headers older than 3.4.0, and
 * exits 1 if the library it loads is older: the floor scripts/fetch-sdl3.sh accepts.
 */
#include <stdio.h>

#include <SDL3/SDL_version.h>

#if !SDL_VERSION_ATLEAST(3, 4, 0)
#error "SDL3 headers older than 3.4.0: run scripts/fetch-sdl3.sh"
#endif

int main(void) {
  int v = SDL_GetVersion();
  printf("SDL %d.%d.%d\n", SDL_VERSIONNUM_MAJOR(v), SDL_VERSIONNUM_MINOR(v), SDL_VERSIONNUM_MICRO(v));
  return v < SDL_VERSIONNUM(3, 4, 0);
}
