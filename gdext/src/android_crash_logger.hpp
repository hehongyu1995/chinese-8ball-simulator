#pragma once

#include <cstdint>
#include <string>

#if defined(__ANDROID__)
#include <dlfcn.h>
#include <fcntl.h>
#include <signal.h>
#include <sys/syscall.h>
#include <unistd.h>
#include <unwind.h>
#include <cstring>
#endif

namespace billiards_diag {

#if defined(__ANDROID__)

namespace detail {

constexpr std::size_t kPathCap = 512;
constexpr std::size_t kAltStackSize = 64 * 1024;
constexpr int kMaxFrames = 24;

inline char g_log_path[kPathCap]{};
inline bool g_installed = false;
inline volatile sig_atomic_t g_handling_crash = 0;
alignas(16) inline uint8_t g_alt_stack[kAltStackSize]{};

struct SavedHandler {
    int sig = 0;
    struct sigaction prev{};
    bool valid = false;
};

constexpr int kCrashSignals[] = {SIGSEGV, SIGBUS, SIGABRT, SIGFPE, SIGILL};
constexpr std::size_t kNumSignals = sizeof(kCrashSignals) / sizeof(kCrashSignals[0]);
inline SavedHandler g_saved[kNumSignals]{};

inline void write_raw(int fd, const char* s, std::size_t n) {
    while (n > 0) {
        ssize_t w = ::write(fd, s, n);
        if (w <= 0) break;
        s += w;
        n -= static_cast<std::size_t>(w);
    }
}

inline void write_str(int fd, const char* s) {
    if (!s) return;
    std::size_t n = 0;
    while (s[n] != '\0') ++n;
    write_raw(fd, s, n);
}

inline void write_hex(int fd, uintptr_t v) {
    char buf[2 + sizeof(uintptr_t) * 2];
    buf[0] = '0';
    buf[1] = 'x';
    constexpr char kHex[] = "0123456789abcdef";
    int digits = 0;
    uintptr_t tmp = v;
    do {
        ++digits;
        tmp >>= 4;
    } while (tmp != 0);
    for (int i = digits - 1; i >= 0; --i) {
        buf[2 + i] = kHex[v & 0xFu];
        v >>= 4;
    }
    write_raw(fd, buf, static_cast<std::size_t>(2 + digits));
}

inline void write_dec(int fd, long long v) {
    char buf[32];
    int pos = 0;
    if (v < 0) {
        write_raw(fd, "-", 1);
        unsigned long long uv = static_cast<unsigned long long>(-(v + 1)) + 1ULL;
        do {
            buf[pos++] = static_cast<char>('0' + (uv % 10ULL));
            uv /= 10ULL;
        } while (uv > 0 && pos < 31);
    } else {
        unsigned long long uv = static_cast<unsigned long long>(v);
        do {
            buf[pos++] = static_cast<char>('0' + (uv % 10ULL));
            uv /= 10ULL;
        } while (uv > 0 && pos < 31);
    }
    for (int i = pos - 1; i >= 0; --i) {
        write_raw(fd, &buf[i], 1);
    }
}

inline const char* sig_name(int sig) {
    switch (sig) {
        case SIGSEGV: return "SIGSEGV";
        case SIGBUS:  return "SIGBUS";
        case SIGABRT: return "SIGABRT";
        case SIGFPE:  return "SIGFPE";
        case SIGILL:  return "SIGILL";
        default:      return "UNKNOWN";
    }
}

inline const char* base_name(const char* path) {
    if (!path) return "<unknown>";
    const char* last = path;
    for (const char* p = path; *p != '\0'; ++p) {
        if (*p == '/') last = p + 1;
    }
    return last;
}

struct UnwindCtx {
    uintptr_t pcs[kMaxFrames]{};
    int count = 0;
};

inline _Unwind_Reason_Code unwind_cb(struct _Unwind_Context* ctx, void* arg) {
    auto* out = static_cast<UnwindCtx*>(arg);
    if (!out || out->count >= kMaxFrames) {
        return _URC_END_OF_STACK;
    }
    uintptr_t pc = _Unwind_GetIP(ctx);
    if (pc != 0) {
        out->pcs[out->count++] = pc;
    }
    return _URC_NO_REASON;
}

inline void crash_signal_handler(int sig, siginfo_t* info, void* uctx) {
    if (g_handling_crash) {
        _exit(128 + sig);
    }
    g_handling_crash = 1;

    if (g_log_path[0] != '\0') {
        int fd = ::open(g_log_path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
        if (fd >= 0) {
            write_str(fd, "=== NATIVE CRASH CAPTURED ===\n");
            write_str(fd, "signal: ");
            write_str(fd, sig_name(sig));
            write_str(fd, " (");
            write_dec(fd, sig);
            write_str(fd, ")\n");
            if (info) {
                write_str(fd, "si_code: ");
                write_dec(fd, info->si_code);
                write_str(fd, "\nfault_addr: ");
                write_hex(fd, reinterpret_cast<uintptr_t>(info->si_addr));
                write_str(fd, "\n");
            }
            write_str(fd, "pid: ");
            write_dec(fd, static_cast<long long>(::getpid()));
            write_str(fd, "  tid: ");
            write_dec(fd, static_cast<long long>(::syscall(SYS_gettid)));
            write_str(fd, "\nbacktrace:\n");

            UnwindCtx uw{};
            _Unwind_Backtrace(&unwind_cb, &uw);
            for (int i = 0; i < uw.count; ++i) {
                uintptr_t pc = uw.pcs[i];
                write_str(fd, "  #");
                if (i < 10) write_raw(fd, "0", 1);
                write_dec(fd, i);
                write_str(fd, " pc=");
                write_hex(fd, pc);

                Dl_info dli{};
                if (::dladdr(reinterpret_cast<void*>(pc), &dli) != 0) {
                    write_str(fd, "  ");
                    write_str(fd, base_name(dli.dli_fname));
                    if (dli.dli_fbase) {
                        uintptr_t off = pc - reinterpret_cast<uintptr_t>(dli.dli_fbase);
                        write_str(fd, "+");
                        write_hex(fd, off);
                    }
                    if (dli.dli_sname) {
                        write_str(fd, " (");
                        write_str(fd, dli.dli_sname);
                        if (dli.dli_saddr) {
                            uintptr_t soff = pc - reinterpret_cast<uintptr_t>(dli.dli_saddr);
                            write_str(fd, "+");
                            write_hex(fd, soff);
                        }
                        write_str(fd, ")");
                    }
                }
                write_str(fd, "\n");
            }
            ::fsync(fd);
            ::close(fd);
        }
    }

    // Chain cleanly to previous handler (e.g. Android debuggerd tombstone).
    for (std::size_t i = 0; i < kNumSignals; ++i) {
        if (g_saved[i].sig == sig && g_saved[i].valid) {
            ::sigaction(sig, &g_saved[i].prev, nullptr);
            if ((g_saved[i].prev.sa_flags & SA_SIGINFO) && g_saved[i].prev.sa_sigaction) {
                g_saved[i].prev.sa_sigaction(sig, info, uctx);
                return;
            }
            if (g_saved[i].prev.sa_handler != SIG_DFL && g_saved[i].prev.sa_handler != SIG_IGN && g_saved[i].prev.sa_handler) {
                g_saved[i].prev.sa_handler(sig);
                return;
            }
            break;
        }
    }
    ::signal(sig, SIG_DFL);
    ::raise(sig);
}

}  // namespace detail

inline bool install_native_crash_logger(const std::string& log_path) {
    if (log_path.empty() || log_path.size() >= detail::kPathCap) {
        return false;
    }
    std::memcpy(detail::g_log_path, log_path.c_str(), log_path.size() + 1);
    if (detail::g_installed) {
        return true;
    }

    stack_t ss{};
    ss.ss_sp = detail::g_alt_stack;
    ss.ss_size = detail::kAltStackSize;
    ss.ss_flags = 0;
    ::sigaltstack(&ss, nullptr);

    struct sigaction sa{};
    ::sigemptyset(&sa.sa_mask);
    sa.sa_sigaction = &detail::crash_signal_handler;
    sa.sa_flags = SA_SIGINFO | SA_ONSTACK | SA_RESETHAND;

    for (std::size_t i = 0; i < detail::kNumSignals; ++i) {
        int sig = detail::kCrashSignals[i];
        detail::g_saved[i].sig = sig;
        detail::g_saved[i].valid = (::sigaction(sig, &sa, &detail::g_saved[i].prev) == 0);
    }
    detail::g_installed = true;
    return true;
}

#else

inline bool install_native_crash_logger(const std::string&) {
    return false;
}

#endif

}  // namespace billiards_diag
