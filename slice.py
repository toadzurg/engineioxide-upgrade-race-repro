# Sets a custom EEVDF slice (sched_attr.sched_runtime, SCHED_OTHER) on every thread of the
# given pids. Usage: python3 slice.py <slice_ns> <pid>...
import ctypes, os, sys
class Attr(ctypes.Structure):
    _fields_ = [("size", ctypes.c_uint32), ("policy", ctypes.c_uint32), ("flags", ctypes.c_uint64),
                ("nice", ctypes.c_int32), ("prio", ctypes.c_uint32), ("runtime", ctypes.c_uint64),
                ("deadline", ctypes.c_uint64), ("period", ctypes.c_uint64)]
libc = ctypes.CDLL(None, use_errno=True)
SYS_sched_setattr = 314
slice_ns = int(sys.argv[1])
n = 0
for pid in sys.argv[2:]:
    for tid in os.listdir(f"/proc/{pid}/task"):
        nice = os.getpriority(os.PRIO_PROCESS, int(tid))  # sched_setattr also sets nice
        a = Attr(size=ctypes.sizeof(Attr), policy=0, nice=nice, runtime=slice_ns)
        if libc.syscall(SYS_sched_setattr, int(tid), ctypes.byref(a), 0) != 0:
            print("failed", tid, os.strerror(ctypes.get_errno())); sys.exit(1)
        n += 1
print(f"slice {slice_ns} ns set on {n} threads")
