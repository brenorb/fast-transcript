// Darwin only. Sample the CLI and its current descendants together. RSS and
// Metal allocations overlap the physical footprint and are never added to it.
#include <errno.h>
#include <inttypes.h>
#include <libproc.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/resource.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

extern char **environ;
enum { capacity = 64 };
static pid_t seen[capacity];
static unsigned count;
static uint64_t total, resident, largest_process;

static void sample(pid_t pid) {
    for (unsigned i = 0; i < count; ++i)
        if (seen[i] == pid) return;
    struct rusage_info_v4 usage;
    if (proc_pid_rusage(pid, RUSAGE_INFO_V4, (rusage_info_t *)&usage)) return;
    if (count == capacity) {
        fprintf(stderr, "too many processes for footprint sampler\n");
        exit(2);
    }
    seen[count++] = pid;
    total += usage.ri_phys_footprint;
    resident += usage.ri_resident_size;
    if (usage.ri_lifetime_max_phys_footprint > largest_process)
        largest_process = usage.ri_lifetime_max_phys_footprint;
    pid_t children[capacity] = {0};
    if (proc_listchildpids(pid, children, sizeof(children)) <= 0) return;
    for (unsigned i = 0; i < capacity && children[i] > 0; ++i)
        sample(children[i]);
}

static double seconds(struct timeval value) {
    return value.tv_sec + value.tv_usec / 1e6;
}

int main(int argc, char **argv) {
    if (argc < 3) return 2;
    pid_t pid;
    int error = posix_spawn(&pid, argv[2], NULL, NULL, &argv[2], environ);
    if (error) {
        errno = error;
        perror(argv[2]);
        return 2;
    }
    int status;
    struct rusage usage;
    unsigned samples = 0;
    uint64_t peak = 0, rss_peak = 0, start = clock_gettime_nsec_np(CLOCK_MONOTONIC);
    for (;;) {
        pid_t done = wait4(pid, &status, WNOHANG, &usage);
        if (done == pid) break;
        if (done < 0) {
            if (errno == EINTR) continue;
            return 2;
        }
        count = 0;
        total = resident = 0;
        sample(pid);
        if (total > peak) peak = total;
        if (resident > rss_peak) rss_peak = resident;
        ++samples;
        usleep(2000);
    }
    if (!WIFEXITED(status)) return 1;
    if (WEXITSTATUS(status)) return WEXITSTATUS(status);
    if (!peak || !samples) return 2;
    double elapsed = (clock_gettime_nsec_np(CLOCK_MONOTONIC) - start) / 1e9;
    FILE *out = fopen(argv[1], "wx");
    if (!out) return 2;
    fprintf(out, "{\"tree_peak_bytes\":%" PRIu64 ",\"process_peak_bytes\":%" PRIu64
                 ",\"tree_rss_peak_bytes\":%" PRIu64
                 ",\"mean_interval_ms\":%.4f,\"samples\":%u,\"cpu_s\":%.6f}\n",
            peak, largest_process, rss_peak, elapsed * 1000 / samples, samples,
            seconds(usage.ru_utime) + seconds(usage.ru_stime));
    return fclose(out) != 0;
}
