#include <cuda_runtime.h>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include "translated.cuh"

constexpr unsigned lanes = 4;
constexpr unsigned cuda_warp_size = 32;
constexpr unsigned scratch_words = 32;

static void check(cudaError_t status) {
    if (status != cudaSuccess) {
        std::fprintf(stderr, "CUDA: %s (%d)\n", cudaGetErrorString(status), int(status));
        std::exit(EXIT_FAILURE);
    }
}

static void print_branch(const char* name, uint32_t* device, unsigned warps) {
    uint32_t output[scratch_words];
    check(cudaGetLastError());
    check(cudaMemcpy(output, device, sizeof(output), cudaMemcpyDeviceToHost));
    for (unsigned warp = 0; warp < warps; ++warp) {
        const unsigned base = warp == 0 ? 8 : 16;
        for (unsigned lane = 0; lane < lanes; ++lane)
            std::printf("branch case=%s warp=%u lane=%u out=%08x\n",
                        name, warp, lane, output[base + lane]);
    }
}

int main() {
    uint32_t scratch[scratch_words] = {
        11, 0xffffffff, 33, 0x7fffffff, 3, 2, 9, 1,
        0xdeadbeef, 0xdeadbeef, 0xdeadbeef, 0xdeadbeef
    };
    uint32_t output[scratch_words];
    uint32_t* device;
    check(cudaMalloc(reinterpret_cast<void**>(&device), sizeof(scratch)));

    const unsigned masks[] = {0xf, 0xb};
    for (unsigned mask : masks) {
        check(cudaMemcpy(device, scratch, sizeof(scratch), cudaMemcpyHostToDevice));
        if (mask == 0xf)
            vector_f<<<1, cuda_warp_size>>>(device);
        else
            vector_b<<<1, cuda_warp_size>>>(device);
        check(cudaGetLastError());
        check(cudaMemcpy(output, device, sizeof(output), cudaMemcpyDeviceToHost));
        for (unsigned lane = 0; lane < lanes; ++lane)
            std::printf("vector mask=%x lane=%u a=%08x b=%08x out=%08x\n",
                        mask, lane, scratch[lane], scratch[lanes + lane],
                        output[2 * lanes + lane]);
    }

    // Initialize fresh output storage so an omitted store cannot pass by
    // leaving a result produced by an earlier kernel.
    uint32_t empty[scratch_words] = {};
    check(cudaMemcpy(device, empty, sizeof(empty), cudaMemcpyHostToDevice));
    beq<<<1, 2 * cuda_warp_size>>>(device);
    print_branch("beq", device, 2);
    check(cudaMemcpy(device, empty, sizeof(empty), cudaMemcpyHostToDevice));
    uniform<<<1, cuda_warp_size>>>(device);
    print_branch("uniform", device, 1);
    check(cudaMemcpy(device, empty, sizeof(empty), cudaMemcpyHostToDevice));
    bne<<<1, cuda_warp_size>>>(device);
    print_branch("bne", device, 1);
    check(cudaFree(device));
}
