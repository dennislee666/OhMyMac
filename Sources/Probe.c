#include "Probe.h"
#include <libproc.h>
#include <mach/mach.h>
#include <string.h>
#include <unistd.h>
#include <sys/resource.h>
#include <errno.h>
static uint64_t birth(struct proc_bsdinfo *b) {
  return b->pbi_start_tvsec * 1000000 + b->pbi_start_tvusec;
}
int sameProcess(int pid, uint64_t born) {
  struct proc_bsdinfo b;
  return pid > 1 && pid != getpid() &&
         proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &b, sizeof b) == sizeof b &&
         b.pbi_uid == getuid() && birth(&b) == born;
}
int snapshot(Row *rows, int capacity) {
  int ids[capacity], n = proc_listallpids(ids, sizeof ids), count = 0;
  for (int i = 0; i < n && i < capacity; i++) {
    struct proc_taskallinfo info;
    if (ids[i] <= 0 || proc_pidinfo(ids[i], PROC_PIDTASKALLINFO, 0, &info,
                                    sizeof info) != sizeof info)
      continue;
    Row *r = &rows[count++];
    r->pid = ids[i];
    r->uid = info.pbsd.pbi_uid;
    r->born = birth(&info.pbsd);
    r->cpu = info.ptinfo.pti_total_user + info.ptinfo.pti_total_system;
    r->ram = info.ptinfo.pti_resident_size;
    char path[PROC_PIDPATHINFO_MAXSIZE];
    if (proc_pidpath(r->pid, path, sizeof path) > 0 && strrchr(path, '/'))
      strlcpy(r->name, strrchr(path, '/') + 1, sizeof r->name);
    else if (proc_name(r->pid, r->name, sizeof r->name) <= 0)
      strlcpy(r->name, info.pbsd.pbi_comm, sizeof r->name);
    r->gpu = UINT64_MAX;
    mach_port_t t;
    if (task_name_for_pid(mach_task_self(), r->pid, &t) == KERN_SUCCESS) {
      task_power_info_v2_data_t p = {0};
      mach_msg_type_number_t cnt = TASK_POWER_INFO_V2_COUNT;
      if (!task_info(t, TASK_POWER_INFO_V2, (task_info_t)&p, &cnt))
        r->gpu = p.gpu_energy.task_gpu_utilisation;
      mach_port_deallocate(mach_task_self(), t);
    }
  }
  return count;
}
double cpuLoad(void) {
  static unsigned last[CPU_STATE_MAX];
  static int ready;
  host_cpu_load_info_data_t h;
  mach_msg_type_number_t n = HOST_CPU_LOAD_INFO_COUNT;
  mach_port_t host = mach_host_self();
  int err = host_statistics(host, HOST_CPU_LOAD_INFO, (host_info_t)&h, &n);
  mach_port_deallocate(mach_task_self(), host);
  if (err) {
    ready = 0;
    return -1;
  }
  uint64_t total = 0, idle = 0;
  for (int i = 0; i < CPU_STATE_MAX; i++) {
    unsigned delta = h.cpu_ticks[i] - last[i];
    last[i] = h.cpu_ticks[i];
    total += delta;
    if (i == CPU_STATE_IDLE)
      idle = delta;
  }
  if (!ready) {
    ready = 1;
    return -1;
  }
  return total ? 100.0 * (total - idle) / total : -1;
}
uint64_t usedMemory(void) {
  vm_statistics64_data_t v;
  mach_msg_type_number_t n = HOST_VM_INFO64_COUNT;
  mach_port_t host = mach_host_self();
  int err = host_statistics64(host, HOST_VM_INFO64, (host_info64_t)&v, &n);
  mach_port_deallocate(mach_task_self(), host);
  if (err)
    return UINT64_MAX;
  uint64_t pages =
      (uint64_t)v.internal_page_count + v.wire_count + v.compressor_page_count;
  if (pages < v.purgeable_count)
    return UINT64_MAX;
  return (pages - v.purgeable_count) * vm_kernel_page_size;
}

int readCoreTicks(CoreTicks *out, int capacity) {
  processor_info_array_t info = NULL;
  natural_t count = 0;
  mach_msg_type_number_t length = 0;
  mach_port_t host = mach_host_self();
  kern_return_t result = host_processor_info(host, PROCESSOR_CPU_LOAD_INFO,
                                             &count, &info, &length);
  mach_port_deallocate(mach_task_self(), host);
  if (result != KERN_SUCCESS || !info)
    return 0;
  int written = count > (natural_t)capacity ? -(int)count : 0;
  if (count <= (natural_t)capacity &&
      count <= length / PROCESSOR_CPU_LOAD_INFO_COUNT) {
    processor_cpu_load_info_t cores = (processor_cpu_load_info_t)info;
    for (natural_t i = 0; i < count; i++) {
      out[i] = (CoreTicks){cores[i].cpu_ticks[CPU_STATE_USER],
                           cores[i].cpu_ticks[CPU_STATE_SYSTEM],
                           cores[i].cpu_ticks[CPU_STATE_IDLE],
                           cores[i].cpu_ticks[CPU_STATE_NICE]};
    }
    written = (int)count;
  }
  vm_deallocate(mach_task_self(), (vm_address_t)info,
                length * sizeof(integer_t));
  return written;
}

int readIdleProbe(int pid, IdleProbe *out) {
  struct proc_taskallinfo info;
  struct rusage_info_v2 usage;
  if (pid <= 1 || pid == getpid() ||
      proc_pidinfo(pid, PROC_PIDTASKALLINFO, 0, &info, sizeof info) != sizeof info ||
      info.pbsd.pbi_uid != getuid() ||
      proc_pid_rusage(pid, RUSAGE_INFO_V2, (rusage_info_t *)&usage) != 0)
    return 0;
  int child;
  errno = 0;
  int n = proc_listchildpids(pid, &child, sizeof child);
  if (n < 0 || (n == 0 && errno != 0) || !sameProcess(pid, birth(&info.pbsd))) return 0;
  *out = (IdleProbe){birth(&info.pbsd), info.ptinfo.pti_total_user + info.ptinfo.pti_total_system,
    info.ptinfo.pti_resident_size, usage.ri_diskio_bytesread, usage.ri_diskio_byteswritten, n};
  return 1;
}

int processPrefixRunning(const char *prefix) {
  if (!prefix || !*prefix) return 1;
  int ids[8192];
  int n = proc_listallpids(ids, sizeof ids);
  if (n <= 0 || n >= 8192) return 1; // unknown/truncated process inventory fails closed
  size_t len = strlen(prefix);
  for (int i = 0; i < n; i++) {
    struct proc_bsdinfo info;
    if (ids[i] <= 1 || proc_pidinfo(ids[i], PROC_PIDTBSDINFO, 0, &info, sizeof info) != sizeof info ||
        info.pbi_uid != getuid()) continue;
    char path[PROC_PIDPATHINFO_MAXSIZE] = {0};
    const char *name = path;
    if (proc_pidpath(ids[i], path, sizeof path) > 0 && strrchr(path, '/')) {
      name = strrchr(path, '/') + 1;
    } else if (proc_name(ids[i], path, sizeof path) <= 0) {
      name = info.pbi_comm;
    }
    if (strncmp(name, prefix, len) == 0 && (name[len] == '\0' || name[len] == ' ' || name[len] == '.'))
      return 1;
  }
  return 0;
}
