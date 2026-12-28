#include <stdio.h>
#include <assert.h>
#include "../Windows/FanReadings.h"
int main(int argc,char **argv){
    int32_t value=-1;
    unsigned char binary[4]={0x12,0x34,0,0};
    assert(planetRPMValue(binary,2,0x66706532u,&value) && value==1165);
    float v=1229.8f;
    assert(planetRPMValue((const uint8_t*)&v,4,0x666c7420,&value) && value==1230);
    float invalids[]={-1.0f,NAN,INFINITY,-INFINITY,500000.f};
    for(size_t i=0;i<sizeof(invalids)/sizeof(invalids[0]);i++){
        assert(!planetRPMValue((const uint8_t*)&invalids[i],4,0x666c7420,&value));
    }
    for(unsigned size=0;size<=128;size++){
        assert(!planetRPMValue(binary,size,0,&value));
        if(size!=2)assert(!planetRPMValue(binary,size,0x66706532u,&value));
        if(size!=4)assert(!planetRPMValue(binary,size,0x666c7420,&value));
    }
    assert(!planetRPMValue(NULL,2,0x66706532u,&value));
    assert(!planetRPMValue(binary,2,0x66706532u,NULL));
    assert(!planetFanSample(0,0,&value) && !planetFanSample(0,255,&value));
    assert(planetFanReadings(&value,1)==-1 && planetFanReadings(NULL,6)==-1);
    puts("PASS telemetry decoder, valid fixed/float, invalid formats, sizes, range and bounds");
    if(argc==2 && !strcmp(argv[1],"--sensor")) {
        int32_t samples[6];
        int n=planetFanReadings(samples,6);
        printf("sensor count/status %d\n",n);
        for(int i=0;i<n;i++) printf("Fan %d · actual %d · min %d · max %d rpm\n",i+1,samples[3*i],samples[3*i+1],samples[3*i+2]);
        return n>0 && samples[0]>=0 ? 0:2;
    }
    return 0;
}
