/// Keep the normal two streams for unknown links. More parallel requests
/// hide per-file latency on fast links, but compete for disk I/O on large files.
int uploadConcurrency(int? linkMbps, Iterable<int> sizes) {
  if (linkMbps == null || linkMbps <= 0) return 2;
  if (linkMbps <= 100) return 1;
  if (linkMbps < 1000 || sizes.any((size) => size >= 64 * 1024 * 1024)) return 2;
  return linkMbps >= 5000 ? 4 : 3;
}
