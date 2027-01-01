#include <stdint.h>
typedef struct {
  int pid;
  unsigned uid;
  uint64_t born, cpu, ram, gpu;
  char name[128];
} Row;
int snapshot(Row *rows, int capacity);
int sameProcess(int pid, uint64_t born);
double cpuLoad(void);
uint64_t usedMemory(void);

typedef struct {
  uint32_t user, system, idle, nice;
} CoreTicks;
int readCoreTicks(CoreTicks *out, int capacity);

// A targeted, read-only snapshot. Return failure on missing counters or unknown identity.
typedef struct {
  uint64_t born, cpu, ram, reads, writes;
  int children;
} IdleProbe;
int readIdleProbe(int pid, IdleProbe *out);
// Include background/helper executables when verifying an app family is not in use.
int processPrefixRunning(const char *prefix);
