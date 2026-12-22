#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "nma_runtime.h"

static int8_t b[256*64], sub[256*16];
static uint32_t wide[256*64/4], tiles[256*64/4];
static int32_t row[1024], tiled[1024];
int main(void){
    uint32_t s=33269u;
    for(int K=64;K<=256;K*=4){
        for(int t=0;t<128;++t){
            for(int i=0;i<K*64;++i){
                s=1664525u*s+1013904223u;
                b[i]=(int8_t)((int)(s>>24)-128);
            }
            nma_layout_pack_matrix_b(b,K,64,wide);
            for(int j=0;j<4;++j){
                for(int k=0;k<K;++k)
                    memcpy(sub+k*16,b+k*64+j*16,16);
                nma_layout_pack_matrix_b(sub,K,16,tiles+j*K*4);
            }
            if(memcmp(wide,tiles,(size_t)K*64))return 1;
            for(int k=0;k<K;++k)for(int c=0;c<64;++c){
                int w=((c/4)*(K/4)+k/4)*4+c%4;
                if((uint8_t)(wide[w]>>(8*(k%4)))!=(uint8_t)b[k*64+c])return 2;
            }
        }
        printf("K=%d B-pack 128 cases passed\n",K);
    }
    for(int r=0;r<16;r++)for(int c=0;c<64;c++){
        int i=r*64+c, j=(c/16)*256+r*16+c%16;
        row[i]=i+1; tiled[j]=i+1;
    }
    if(!memcmp(row,tiled,sizeof row))return 3;
    for(int r=0;r<16;r++)for(int c=0;c<64;c++)
        if(row[r*64+c]!=tiled[(c/16)*256+r*16+c%16])return 4;
    puts("C tile order differs from row order, inverse mapping passed");
    return 0;
}
