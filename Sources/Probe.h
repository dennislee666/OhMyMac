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
