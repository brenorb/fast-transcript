#include "tinyasr.h"
#include "tinylid.h"
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <time.h>
static double now(void){struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return t.tv_sec+t.tv_nsec/1e9;}
static uint8_t* readall(const char*p,size_t*n){FILE*f=fopen(p,"rb");if(!f)return NULL;fseek(f,0,SEEK_END);long z=ftell(f);rewind(f);if(z<=0){fclose(f);return NULL;}uint8_t*b=malloc(z);if(!b||fread(b,1,z,f)!=(size_t)z){fclose(f);free(b);return NULL;}fclose(f);*n=z;return b;}
int main(int argc,char**argv){if(argc!=6)return 2;char err[512]={0};size_t ln=0,vn=0;uint8_t*l=readall(argv[3],&ln),*v=readall(argv[2],&vn);if(!l||!v)return 2;TinylidModel *lid=tinylid_load(l,ln);free(l);if(!lid||tinylid_set_vad(lid,v,vn)!=0)return 3;free(v);tinylid_set_threads(lid,4);size_t n=240000;float *audio=calloc(n,sizeof(float));FILE*in=fopen(argv[5],"rb");if(!in)return 3;int16_t pcm[1600];size_t off=0;while(off<n){size_t k=fread(pcm,2,1600,in);if(!k)break;for(size_t j=0;j<k;j++)audio[off+j]=pcm[j]/32768.f;off+=k;}fclose(in);char language[32]={0};float p=0;double start=now();int detected=tinylid_detect(lid,audio,off,"en,es,it,pt",language,sizeof language,&p);printf("{\"kind\":\"lid\",\"resolution\":%d,\"language\":\"%s\",\"p\":%.6f,\"wall_s\":%.6f}\n",detected,language,p,now()-start);if(detected!=1||strcmp(language,argv[4]))return 4;
float silence[32000]={0};int silent=tinylid_detect(lid,silence,32000,"en,es,it,pt",language,sizeof language,&p);printf("{\"kind\":\"silence_lid\",\"resolution\":%d}\n",silent);if(silent!=0)return 5;tinylid_free(lid);
tinyasr_models*m=tinyasr_load_file(argv[1],argv[2],err,sizeof err);if(!m)return 6;tinyasr_set_threads(m,4);tinyasr_session*s=tinyasr_session_new(m,argv[4],NULL,4,0,err,sizeof err);if(!s){fprintf(stderr,"%s\n",err);return 7;}start=now();for(size_t i=0;i<off;i+=1600){size_t k=off-i<1600?off-i:1600;const char*x=tinyasr_session_push(s,audio+i,k);if(x&&strcmp(x,"[]"))printf("{\"kind\":\"push\",\"fed_s\":%.4f,\"elapsed_s\":%.6f,\"events\":%s}\n",(i+k)/16000.0,now()-start,x);}
const char*x=tinyasr_session_finish(s);printf("{\"kind\":\"finish\",\"fed_s\":%.4f,\"elapsed_s\":%.6f,\"events\":%s}\n",off/16000.0,now()-start,x?x:"[]");tinyasr_session_free(s);tinyasr_free(m);free(audio);return 0;}
