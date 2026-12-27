#define _GNU_SOURCE

#include <assert.h>
#include <fcntl.h>
#include <openssl/ssl.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

static void *check_zoneinfo(void *context) {
  int result = pthread_barrier_wait(context);
  assert(result == 0 || result == PTHREAD_BARRIER_SERIAL_THREAD);
  struct stat info;
  assert(stat("/usr/share/zoneinfo", &info) == 0 && S_ISDIR(info.st_mode));
  int dirfd = open("/usr/share/zoneinfo", O_RDONLY | O_DIRECTORY);
  assert(dirfd >= 0);
  assert(close(dirfd) == 0);
  FILE *file = fopen("/usr/share/zoneinfo/UTC", "r");
  assert(file != NULL);
  assert(fclose(file) == 0);
  return NULL;
}

static void check_concurrent_redirect(void) {
  pthread_t workers[8];
  pthread_barrier_t barrier;
  assert(pthread_barrier_init(&barrier, NULL,
                              sizeof(workers) / sizeof(workers[0])) == 0);
  for (size_t i = 0; i < sizeof(workers) / sizeof(workers[0]); i++) {
    assert(pthread_create(&workers[i], NULL, check_zoneinfo, &barrier) == 0);
  }
  for (size_t i = 0; i < sizeof(workers) / sizeof(workers[0]); i++) {
    assert(pthread_join(workers[i], NULL) == 0);
  }
  assert(pthread_barrier_destroy(&barrier) == 0);
}

static void unexpected_cleanup(void) {
  fputs("OpenSSL cleanup ran during process exit\n", stderr);
  _Exit(EXIT_FAILURE);
}

int main(void) {
  assert(OPENSSL_init_ssl(0, NULL) == 1);
  assert(OPENSSL_atexit(unexpected_cleanup) == 1);
  check_concurrent_redirect();
  assert(access("/bin/ps", X_OK) == 0);
  assert(access("/usr/bin/lsof", X_OK) == 0);
  assert(access("/usr/bin/which", X_OK) == 0);
  return 0;
}
