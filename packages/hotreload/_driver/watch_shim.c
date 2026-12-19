#define _GNU_SOURCE
#include <sys/inotify.h>
#include <unistd.h>
#include <string.h>
#include <errno.h>
#include <stdlib.h>

/*
 * hotreload C shim: an inotify-based file watcher for the hot-reload dev server.
 *
 * inotify watches a directory for filesystem events (create, modify, delete,
 * move). The watcher is nonblocking: hot_reload_read returns the next event if
 * one is ready, or 0 if none (the driver then waits for readability via ASIO and
 * retries). Events are reported as (wd, mask, name) triples; the driver maps the
 * watch descriptor back to a path and decides what to do (rebuild, refresh).
 *
 * This is the foundation of the full-stack Pony framework's hot reload: edit a
 * file, inotify fires, the driver rebuilds and pushes the change to the browser.
 */

// Create a nonblocking inotify instance. Returns the inotify fd or a negative
// errno-encoded value.
long hot_reload_init(void) {
  int fd = inotify_init1(IN_NONBLOCK | IN_CLOEXEC);
  if (fd < 0) {
    return -errno;
  }
  return fd;
}

// Add a watch on path for the given event mask (a bitmask of IN_* flags).
// Returns the watch descriptor (>= 0) or a negative errno-encoded value.
long hot_reload_add_watch(long inotify_fd, const char *path, uint32_t mask) {
  int wd = inotify_add_watch((int)inotify_fd, path, mask);
  if (wd < 0) {
    return -errno;
  }
  return (long)wd;
}

// Remove a watch. Returns 0 or a negative errno.
long hot_reload_rm_watch(long inotify_fd, long wd) {
  if (inotify_rm_watch((int)inotify_fd, (int)wd) < 0) {
    return -errno;
  }
  return 0;
}

// Read one event into buf (a caller-provided buffer of at least EVENT_BUF_LEN
// bytes). Returns the number of bytes read (> 0), 0 if no event is ready
// (EAGAIN), or a negative errno. The event layout is struct inotify_event:
//   int32 wd, uint32 mask, uint32 cookie, uint32 len, char name[len]
// The driver parses this layout.
long hot_reload_read(long inotify_fd, void *buf, long buf_len) {
  ssize_t n = read((int)inotify_fd, buf, (size_t)buf_len);
  if (n < 0) {
    if (errno == EAGAIN || errno == EWOULDBLOCK) {
      return 0;
    }
    return -errno;
  }
  return (long)n;
}

// Close the inotify instance. Returns 0 or a negative errno.
long hot_reload_close(long inotify_fd) {
  if (close((int)inotify_fd) < 0) {
    return -errno;
  }
  return 0;
}

// The inotify event mask constants the driver uses, so Pony does not hardcode
// magic numbers that could drift from the kernel headers.
uint32_t hot_reload_mask_modify(void) { return IN_MODIFY; }
uint32_t hot_reload_mask_create(void) { return IN_CREATE; }
uint32_t hot_reload_mask_delete(void) { return IN_DELETE; }
uint32_t hot_reload_mask_move(void) { return IN_MOVED_FROM | IN_MOVED_TO; }
uint32_t hot_reload_mask_all(void) {
  return IN_MODIFY | IN_CREATE | IN_DELETE | IN_MOVED_FROM | IN_MOVED_TO |
         IN_CLOSE_WRITE;
}