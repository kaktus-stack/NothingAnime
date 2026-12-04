#include <dlfcn.h>

#include "my_application.h"

int main(int argc, char** argv) {
  // Ensure libgcc_s is promoted in global symbol lookup before GTK/Flutter.
  void* gcc_handle = dlopen("libgcc_s.so.1", RTLD_NOW | RTLD_GLOBAL);
  (void)gcc_handle;
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
