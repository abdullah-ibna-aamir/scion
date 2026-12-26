# Windows ARM64 guest runtime tests

Build the host and the guest Foundation and compat/arm64-* supplements, and copy the runtime dylibs into the host's lib folder. On Windows ARM64, run the PowerShell test runner with -LocalSocket -Pages -MachMemory -Supplements. Add -Symlinks only where link creation is supported. AppKit and packaging follow separately. Only test trusted guests.

The `signal_self` fixture checks sigaction/raise, SA_SIGINFO, signal() dispositions, self-directed pthread_kill and the current native ARM64 cross-thread ENOTSUP boundary. This is not asynchronous-signal or signal-mask support.
