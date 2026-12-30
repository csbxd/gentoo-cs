// SPDX-License-Identifier: MIT
// Exercise direct peer loads/stores as well as CUDA copy engines.
#include <cuda_runtime.h>
#include <algorithm>
#include <chrono>
#include <climits>
#include <cstdio>
#include <cstdlib>
#include <stdexcept>
#include <string>
#include <vector>

static void ck(cudaError_t s) {
    if (s != cudaSuccess) throw std::runtime_error(cudaGetErrorString(s));
}
using U64 = unsigned long long;
struct Errors { U64 count, first; };
__device__ static unsigned pattern(U64 i, unsigned seed) {
    return unsigned(i)*2654435761u ^ unsigned(i>>32)*2246822519u ^ seed;
}
__global__ void fill(unsigned* p, U64 n, unsigned seed) {
    for (U64 i=U64(blockIdx.x)*blockDim.x+threadIdx.x;i<n;i+=U64(gridDim.x)*blockDim.x)
        p[i]=pattern(i,seed);
    __threadfence_system();
}
__global__ void verify(const unsigned* p,U64 n,unsigned seed,Errors* errors) {
    U64 count=0,first=ULLONG_MAX;
    for (U64 i=U64(blockIdx.x)*blockDim.x+threadIdx.x;i<n;i+=U64(gridDim.x)*blockDim.x)
        if (p[i]!=pattern(i,seed)) {++count;first=min(first,i);}
    if (count) {atomicAdd(&errors->count,count);atomicMin(&errors->first,first);}
}
static void check_data(int gpu,const unsigned* ptr,U64 n,unsigned seed,Errors* counter) {
    ck(cudaSetDevice(gpu));Errors initial{0,ULLONG_MAX};
    ck(cudaMemcpy(counter,&initial,sizeof(initial),cudaMemcpyHostToDevice));
    verify<<<1024,256>>>(ptr,n,seed,counter);ck(cudaGetLastError());ck(cudaDeviceSynchronize());
    Errors result;ck(cudaMemcpy(&result,counter,sizeof(result),cudaMemcpyDeviceToHost));
    if (result.count) throw std::runtime_error("peer data mismatch count="+std::to_string(result.count)+" first_word="+std::to_string(result.first));
}
static float elapsed(cudaEvent_t begin,cudaEvent_t end) {
    ck(cudaEventSynchronize(end));float ms;ck(cudaEventElapsedTime(&ms,begin,end));return ms;
}
static double median(std::vector<double> v) {std::sort(v.begin(),v.end());return v[v.size()/2];}
int main(int argc,char** argv) {
    try {
        int count=0;ck(cudaGetDeviceCount(&count));if(count!=2)throw std::runtime_error("exactly two visible CUDA GPUs are required");
        U64 gib=argc>1?std::stoull(argv[1]):30;if(gib<1||gib>30)throw std::runtime_error("large-memory GiB must be 1..30");
        const size_t bytes=size_t(gib)<<30,chunk=size_t(256)<<20;const U64 words=bytes/4;
        int can[2];char bdf[2][32];
        for(int i=0;i<2;++i) {ck(cudaDeviceCanAccessPeer(&can[i],i,1-i));ck(cudaDeviceGetPCIBusId(bdf[i],32,i));}
        std::fprintf(stderr,"CUDA peer access: 0->1=%d, 1->0=%d; %s <-> %s\n",can[0],can[1],bdf[0],bdf[1]);
        if(!can[0]||!can[1])throw std::runtime_error("CUDA reports peer access unsupported; no host-copy fallback accepted");
        unsigned* big[2];unsigned* small[2];Errors* error[2];cudaStream_t stream[2];cudaEvent_t begin[2],end[2];
        unsigned seeds[2]={0x408001u,0x408081u};
        for(int i=0;i<2;++i) {
            ck(cudaSetDevice(i));auto s=cudaDeviceEnablePeerAccess(1-i,0);
            if(s!=cudaErrorPeerAccessAlreadyEnabled)ck(s);else cudaGetLastError();
            ck(cudaMalloc(&big[i],bytes));ck(cudaMalloc(&small[i],chunk));ck(cudaMalloc(&error[i],sizeof(Errors)));
            ck(cudaStreamCreate(&stream[i]));ck(cudaEventCreate(&begin[i]));ck(cudaEventCreate(&end[i]));
            fill<<<1024,256>>>(big[i],words,seeds[i]);ck(cudaGetLastError());ck(cudaDeviceSynchronize());
        }
        // These kernels directly dereference the other GPU's pointer. A staged
        // cudaMemcpyPeer fallback cannot make this test pass.
        for(int reader=0;reader<2;++reader) {
            int owner=1-reader;
            check_data(reader,big[owner],words,seeds[owner],error[reader]);
            std::fprintf(stderr,"GPU%d direct read of GPU%d: %llu GiB verified\n",reader,owner,gib);
            unsigned new_seed=0xbad000u+reader;
            ck(cudaSetDevice(reader));fill<<<1024,256>>>(big[owner],words,new_seed);
            ck(cudaGetLastError());ck(cudaDeviceSynchronize());
            seeds[owner]=new_seed;check_data(owner,big[owner],words,new_seed,error[owner]);
            std::fprintf(stderr,"GPU%d direct write to GPU%d: %llu GiB verified\n",reader,owner,gib);
        }
        double gbps[2],latency[2];
        for(int src=0;src<2;++src) {
            int dst=1-src;ck(cudaSetDevice(dst));std::vector<double> bandwidth,lat;
            for(int warm=0;warm<5;++warm)ck(cudaMemcpyPeerAsync(small[dst],dst,big[src],src,chunk,stream[dst]));
            ck(cudaStreamSynchronize(stream[dst]));
            for(int trial=0;trial<5;++trial) {
                ck(cudaEventRecord(begin[dst],stream[dst]));
                for(int k=0;k<32;++k)ck(cudaMemcpyPeerAsync(small[dst],dst,big[src],src,chunk,stream[dst]));
                ck(cudaEventRecord(end[dst],stream[dst]));
                bandwidth.push_back(double(chunk)*32/(elapsed(begin[dst],end[dst])*1e6));
                ck(cudaEventRecord(begin[dst],stream[dst]));
                for(int k=0;k<1000;++k)ck(cudaMemcpyPeerAsync(small[dst],dst,big[src],src,4,stream[dst]));
                ck(cudaEventRecord(end[dst],stream[dst]));lat.push_back(elapsed(begin[dst],end[dst]));
            }
            gbps[src]=median(bandwidth);latency[src]=median(lat); // ms/1000 * 1000 = us
            ck(cudaMemcpyPeerAsync(small[dst],dst,big[src],src,chunk,stream[dst]));
            ck(cudaStreamSynchronize(stream[dst]));check_data(dst,small[dst],chunk/4,seeds[src],error[dst]);
            std::fprintf(stderr,"GPU%d->GPU%d: %.3f GB/s, 4-byte copy %.3f us\n",src,dst,gbps[src],latency[src]);
        }
        std::vector<double> duplex;
        for(int trial=0;trial<5;++trial) {
            auto t=std::chrono::steady_clock::now();
            for(int k=0;k<32;++k)for(int dst=0;dst<2;++dst) {
                ck(cudaSetDevice(dst));ck(cudaMemcpyPeerAsync(small[dst],dst,big[1-dst],1-dst,chunk,stream[dst]));
            }
            for(int i=0;i<2;++i) {ck(cudaSetDevice(i));ck(cudaStreamSynchronize(stream[i]));}
            double sec=std::chrono::duration<double>(std::chrono::steady_clock::now()-t).count();
            duplex.push_back(2.0*chunk*32/sec/1e9);
        }
        for(int dst=0;dst<2;++dst)check_data(dst,small[dst],chunk/4,seeds[1-dst],error[dst]);
        std::printf("{\"passed\":true,\"gpu0\":\"%s\",\"gpu1\":\"%s\",\"peer_access\":[1,1],\"large_gib_per_gpu\":%llu,\"direct_peer_read_write\":true,\"mismatches\":0,\"copy_bytes\":%zu,\"copy_trials\":5,\"gb_s_0_to_1\":%.6f,\"gb_s_1_to_0\":%.6f,\"bidirectional_aggregate_gb_s\":%.6f,\"copy_4byte_latency_us_0_to_1\":%.6f,\"copy_4byte_latency_us_1_to_0\":%.6f}\n",
            bdf[0],bdf[1],gib,chunk,gbps[0],gbps[1],median(duplex),latency[0],latency[1]);
        for(int i=0;i<2;++i) {
            ck(cudaSetDevice(i));ck(cudaEventDestroy(begin[i]));ck(cudaEventDestroy(end[i]));ck(cudaStreamDestroy(stream[i]));
            ck(cudaFree(error[i]));ck(cudaFree(small[i]));ck(cudaFree(big[i]));ck(cudaDeviceDisablePeerAccess(1-i));
        }
        return 0;
    } catch(const std::exception& e) {std::fprintf(stderr,"cuda-p2p-check: %s\n",e.what());return 1;}
}
