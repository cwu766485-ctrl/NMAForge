#include "model_image.h"
#include <stdio.h>
#include <stdlib.h>
#include <inttypes.h>
#define SEED 20261218u
static uint32_t prng(uint32_t *r) { uint32_t x=*r; x^=x<<13; x^=x>>17; x^=x<<5; return *r=x; }
static int write_words(const char *path, const void *p, size_t n)
{
    FILE *f=fopen(path,"wb"); if (!f) return 1;
    int failed=fwrite(p,1,n,f)!=n; return fclose(f)!=0 || failed;
}
#define WRITE_TENSOR(p,n) if (fwrite(p,sizeof(*(p)),n,weights)!=(n)) return 1;
static void words(FILE *f,const char *name,const int32_t *v,size_t n)
{
    fprintf(f,"static const int32_t %s[%zu] = {\n",name,n);
    for(size_t i=0;i<n;i++) fprintf(f,"%" PRId32 ",%s",v[i],i%16==15?"\n":" ");
    fputs("};\n",f);
}
int main(void)
{
    nma_gpt2_cfg_t gc=nma_gpt2_default_cfg(); nma_vit_cfg_t vc=nma_vit_default_cfg();
    nma_gpt2_weights_t g; nma_vit_weights_t v;
    uint32_t tokens[16], r=SEED; int8_t img[1024]; int32_t gl[4096],vl[16], layers[4096];
    FILE *h=fopen("model_fixture.h","w"), *weights;
    if (!h || nma_gpt2_weights_init(&g,&gc,SEED) || nma_vit_weights_init(&v,&vc,SEED)) return 1;
    fprintf(h,"#ifndef NMA_RC_FIXTURE_H\n#define NMA_RC_FIXTURE_H\n#define RC_SEED %uu\n#define RC_GPT_CRC 0x%08xu\n#define RC_VIT_CRC 0x%08xu\n",SEED,rc_gpt_crc(&g),rc_vit_crc(&v));
    fputs("static const uint32_t rc_tokens[16]={",h); for(unsigned i=0;i<16;i++){tokens[i]=prng(&r)%256;fprintf(h,"%u,",tokens[i]);} fputs("};\n",h);
    r=SEED; fputs("static const int8_t rc_image[1024]={\n",h);for(unsigned i=0;i<1024;i++){img[i]=(int8_t)((int32_t)(prng(&r)%32)-16);fprintf(h,"%d,%s",img[i],i%32==31?"\n":" ");} fputs("};\n",h);
    if(write_words("gpt_input.bin",tokens,sizeof(tokens)) || write_words("vit_input.bin",img,sizeof(img))) return 1;
    weights=fopen("gpt_weights.bin","wb"); if(!weights)return 1; RC_GPT_TENSORS(WRITE_TENSOR,&g) if(fclose(weights))return 1;
    weights=fopen("vit_weights.bin","wb"); if(!weights)return 1; RC_VIT_TENSORS(WRITE_TENSOR,&v) if(fclose(weights))return 1;
    nma_model_tiny_gpt2_cpu_ref_layers(&g,tokens,gl,layers); words(h,"rc_gpt_layers",layers,4096); words(h,"rc_gpt_logits",gl,4096);
    if(write_words("gpt_layers.bin",layers,sizeof(layers))||write_words("gpt_logits.bin",gl,sizeof(gl)))return 1;
    nma_model_tiny_vit_cpu_ref_layers(&v,img,vl,layers);words(h,"rc_vit_layers",layers,4096);words(h,"rc_vit_logits",vl,16);
    if(write_words("vit_layers.bin",layers,sizeof(layers))||write_words("vit_logits.bin",vl,sizeof(vl)))return 1;
    fputs("#endif\n",h); if(fclose(h)) return 1;
    printf("MODEL_IMAGE seed=%u GPT_CRC=%08x VIT_CRC=%08x\n",SEED,rc_gpt_crc(&g),rc_vit_crc(&v));
    nma_gpt2_weights_free(&g);nma_vit_weights_free(&v);return 0;
}
