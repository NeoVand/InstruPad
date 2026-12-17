#include "include/Timing.h"
#include <algorithm>
#include <atomic>
#include <mach/mach_time.h>

static_assert(std::atomic<uint64_t>::is_always_lock_free);

// Each gesture reserves a timestamp, then publishes its bit. The audio
// callback takes all published bits in one exchange. It never has to wait for
// an interrupted producer. If 64 marks are outstanding, skip excess measurements
// without dropping DSP commands or blocking the performance thread.
struct RSTiming {
    std::atomic<uint64_t> next{0};
    std::atomic<uint64_t> ready{0};
    std::atomic<uint64_t> starts[64]{};

    static constexpr int capacity = 256;
    std::atomic<uint64_t> delays[capacity]{}; // ticks + 1 so zero means unused
    unsigned int cursor = 0;                  // only touched by the audio thread
};

RSTiming *rsTimingCreate(void) { return new RSTiming{}; }
void rsTimingDestroy(RSTiming *timing) { delete timing; }

void rsTimingMark(RSTiming *timing, uint64_t hostTick) {
    uint64_t now = hostTick ? hostTick : mach_absolute_time();
    uint64_t index = timing->next.fetch_add(1, std::memory_order_relaxed) % 64;
    uint64_t free = 0;
    if (timing->starts[index].compare_exchange_strong(free, now, std::memory_order_relaxed))
        timing->ready.fetch_or(uint64_t(1) << index, std::memory_order_release);
}

void rsTimingCallback(RSTiming *timing, uint64_t hostTick) {
    auto mask = timing->ready.exchange(0, std::memory_order_acquire);
    if (!mask) return;
    const uint64_t now = hostTick ? hostTick : mach_absolute_time();
    while (mask) {
        auto index = __builtin_ctzll(mask);
        auto start = timing->starts[index].exchange(0, std::memory_order_relaxed);
        if (start && now >= start) {
            auto& result = timing->delays[timing->cursor++ % RSTiming::capacity];
            result.store(now - start + 1, std::memory_order_relaxed);
        }
        mask &= mask - 1;
    }
}

int64_t rsTimingP95(const RSTiming *timing) {
    uint64_t snapshot[RSTiming::capacity];
    int n = 0;
    for (const auto& value : timing->delays) {
        if (auto ticks = value.load(std::memory_order_relaxed)) snapshot[n++] = ticks - 1;
    }
    if (!n) return -1;
    const int index = (95 * n - 1) / 100;
    std::nth_element(snapshot, snapshot + index, snapshot + n);
    return static_cast<int64_t>(snapshot[index]);
}

void rsTimingReset(RSTiming *timing) {
    auto mask = timing->ready.exchange(0, std::memory_order_acquire);
    while (mask) {
        timing->starts[__builtin_ctzll(mask)].store(0, std::memory_order_relaxed);
        mask &= mask - 1;
    }
    for (auto& delay : timing->delays) delay.store(0, std::memory_order_relaxed);
}
