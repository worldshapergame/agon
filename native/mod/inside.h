// native/mod/inside.h (WS2): between inside.c and compiler.cpp: the heap of the compiler, and the way out of a job.
#pragma once
#include <stdbool.h>
#ifdef __cplusplus
extern "C" {
#endif
extern volatile bool agonc_busy;                                  // malloc or free is at work: nobody may leave now
extern volatile bool agonc_held;                                  // the same for a longer piece of work that cannot be left half done
extern volatile bool agonc_stopping;                              // somebody wants the job to end
void agonc_leave(void);                                           // ends the job, does not come back
#ifdef __cplusplus
}
#endif
