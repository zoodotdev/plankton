#include "plankton.h"
#include <stdio.h>

static bool connect(void *name) {
  printf("%s connected\n", (char *)name);
  return true;
}

static void disconnect(void *name) {
  printf("%s disconnected\n", (char *)name);
}

int main(void) {
  pk_registry app = {0};
  const pk_resource grid = {"Microgrid", connect, disconnect, NULL};
  const pk_resource feed = {"Solar feed", connect, disconnect,
                            (const pk_resource *[]){&grid, NULL}};
  const pk_resource *needs[] = {&feed, NULL};
  const pk_entry courtyard = {.name = "notices",
                              .handle = 1,
                              .rank = PK_NORMAL,
                              .key = "marquee",
                              .value = (uintptr_t)"Seed swap in the courtyard"};
  const pk_entry bikes = {
      .name = "notices",
      .handle = 2,
      .rank = PK_HIGH,
      .key = "marquee",
      .value = (uintptr_t)"Surplus solar! Charge your bike for free"};
  const pk_factory features[] = {{needs, &courtyard, 1}, {needs, &bikes, 1}};

  const size_t counts[] = {1, 2, 1};
  for (size_t i = 0; i < 3; ++i) {
    if (pk_configure(&app, features, counts[i]) != PK_OK) {
      pk_dispose(&app);
      return 1;
    }
    pk_values notices = pk_get(&app, "notices");
    for (size_t j = 0; j < notices.count; ++j)
      puts((const char *)notices.data[j]);
  }
  return pk_dispose(&app) != PK_OK;
}
