#define _POSIX_C_SOURCE 200809L
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include "moonbit.h"

static char *path_string(moonbit_bytes_t bytes) {
  size_t length = (size_t)Moonbit_array_length(bytes);
  if (length == 0 || memchr(bytes, 0, length) != NULL) return NULL;
  char *path = malloc(length + 1);
  if (path != NULL) {
    memcpy(path, bytes, length);
    path[length] = '\0';
  }
  return path;
}

static char *optional_path_string(moonbit_bytes_t bytes, int *has_path) {
  size_t length = (size_t)Moonbit_array_length(bytes);
  if (length == 0) {
    *has_path = 0;
    return NULL;
  }
  *has_path = 1;
  return path_string(bytes);
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t bifnet_read_file(moonbit_bytes_t input, int32_t *ok) {
  *ok = 0;
  char *path = path_string(input);
  if (path == NULL) return moonbit_make_bytes_raw(0);
  int fd = open(path, O_RDONLY | O_NONBLOCK);
  free(path);
  if (fd < 0) return moonbit_make_bytes_raw(0);

  struct stat info;
  if (fstat(fd, &info) != 0 || !S_ISREG(info.st_mode) ||
      info.st_size < 0 || info.st_size > INT32_MAX) {
    close(fd);
    return moonbit_make_bytes_raw(0);
  }
  int32_t size = (int32_t)info.st_size;
  moonbit_bytes_t data = moonbit_make_bytes_raw(size);
  size_t offset = 0;
  while (offset < (size_t)size) {
    ssize_t count = read(fd, data + offset, (size_t)size - offset);
    if (count < 0 && errno == EINTR) continue;
    if (count <= 0) break;
    offset += (size_t)count;
  }
  unsigned char extra;
  ssize_t tail;
  do {
    tail = read(fd, &extra, 1);
  } while (tail < 0 && errno == EINTR);
  if (close(fd) == 0 && offset == (size_t)size && tail == 0) {
    *ok = 1;
  }
  return data;
}

static int same_file(const struct stat *left, const struct stat *right) {
  return left->st_dev == right->st_dev && left->st_ino == right->st_ino;
}

/* 1: writable destination kind, 0: file/path error, -1: aliases input or extra. */
static int check_destination(const char *out, const char *input,
                             const char *extra, int has_extra) {
  struct stat input_info, extra_info, out_info;
  if (!out || !input || stat(input, &input_info) != 0 ||
      !S_ISREG(input_info.st_mode)) {
    return 0;
  }
  if (has_extra) {
    if (!extra || stat(extra, &extra_info) != 0 || !S_ISREG(extra_info.st_mode)) {
      return 0;
    }
  }
  if (stat(out, &out_info) != 0) {
    return errno == ENOENT ? 1 : 0;
  }
  if (same_file(&out_info, &input_info)) return -1;
  if (has_extra && same_file(&out_info, &extra_info)) return -1;
  return S_ISREG(out_info.st_mode) ? 1 : 0;
}

MOONBIT_FFI_EXPORT
int32_t bifnet_check_destination(moonbit_bytes_t out_bytes,
                                 moonbit_bytes_t input_bytes,
                                 moonbit_bytes_t extra_bytes) {
  char *out = path_string(out_bytes);
  char *input = path_string(input_bytes);
  int has_extra = 0;
  char *extra = optional_path_string(extra_bytes, &has_extra);
  int status = check_destination(out, input, extra, has_extra);
  free(out);
  free(input);
  free(extra);
  return status;
}

MOONBIT_FFI_EXPORT
int32_t bifnet_console(moonbit_bytes_t data, int32_t to_stderr) {
#ifdef SIGPIPE
  if (signal(SIGPIPE, SIG_IGN) == SIG_ERR) return 0;
#endif
  FILE *stream = to_stderr ? stderr : stdout;
  size_t length = (size_t)Moonbit_array_length(data);
  return fwrite(data, 1, length, stream) == length && fflush(stream) == 0;
}

/* 1: published, 0: I/O error, -1: aliases input/extra. */
static int write_atomic(const char *out, const char *input, const char *extra,
                        int has_extra, moonbit_bytes_t data) {
  int status = check_destination(out, input, extra, has_extra);
  if (status != 1) return status;

  const char *slash = strrchr(out, '/');
  size_t directory = slash == NULL ? 0 : (size_t)(slash - out) + 1;
  const char suffix[] = ".bifnet-XXXXXX";
  char *temp = malloc(directory + sizeof(suffix));
  if (temp == NULL) return 0;
  memcpy(temp, out, directory);
  memcpy(temp + directory, suffix, sizeof(suffix));
  int fd = mkstemp(temp);
  if (fd < 0) {
    free(temp);
    return 0;
  }
  size_t length = (size_t)Moonbit_array_length(data);
  size_t offset = 0;
  while (offset < length) {
    ssize_t count = write(fd, data + offset, length - offset);
    if (count < 0 && errno == EINTR) continue;
    if (count <= 0) break;
    offset += (size_t)count;
  }
  int synced = offset == length && fsync(fd) == 0;
  status = close(fd) == 0 && synced ? 1 : 0;
  if (status == 1) status = check_destination(out, input, extra, has_extra);
  if (status == 1 && rename(temp, out) != 0) status = 0;
  if (status != 1) unlink(temp);
  free(temp);
  return status;
}

MOONBIT_FFI_EXPORT
int32_t bifnet_write_atomic(moonbit_bytes_t out_bytes,
                            moonbit_bytes_t input_bytes,
                            moonbit_bytes_t extra_bytes,
                            moonbit_bytes_t data) {
  char *out = path_string(out_bytes);
  char *input = path_string(input_bytes);
  int has_extra = 0;
  char *extra = optional_path_string(extra_bytes, &has_extra);
  int status = write_atomic(out, input, extra, has_extra, data);
  free(out);
  free(input);
  free(extra);
  return status;
}

MOONBIT_FFI_EXPORT
void bifnet_exit(int32_t code) {
  exit(code);
}
