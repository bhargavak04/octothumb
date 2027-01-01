// Swift can't call shm_open directly because it takes a variable number of arguments.
#include <sys/mman.h>
#include <sys/stat.h>
#include <fcntl.h>
static inline int octo_shm_open(const char *name) { return shm_open(name, O_RDWR | O_CREAT, 0600); }
