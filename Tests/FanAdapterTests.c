// Substitute the IOKit boundary while exercising the same adapter as the optional app.
// No hardware calls or writes in this executable. Test responses contain made-up values.
#include <IOKit/IOKitLib.h>
#include <assert.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static CFMutableDictionaryRef fixtureMatch(const char *name);
static io_service_t fixtureFind(mach_port_t port, CFDictionaryRef matching);
static kern_return_t fixtureOpen(io_service_t service,task_port_t task,uint32_t interface,io_connect_t *address);
static kern_return_t fixtureRelease(io_object_t service);
static kern_return_t fixtureClose(io_connect_t connection);
static kern_return_t fixtureCall(mach_port_t channel,uint32_t selector,const void *input,size_t count,void *output,size_t *size);
#define IOServiceMatching fixtureMatch
#define IOServiceGetMatchingService fixtureFind
#define IOServiceOpen fixtureOpen
#define IOObjectRelease fixtureRelease
#define IOServiceClose fixtureClose
#define IOConnectCallStructMethod fixtureCall
#include "../Windows/FanReadings.h"

enum Fault { OK, NO_SERVICE, NO_ACCESS, ERROR_REPLY, SHORT_REPLY, BAD_RESULT, BAD_STATE, BAD_FORMAT, BAD_LENGTH, COMBO };
static struct {
    enum Fault fault;
    int fans,opens,closes,releases;
    int packet,requests;
    uint16_t seen;
} test;

static CFMutableDictionaryRef fixtureMatch(const char *name) {
    assert(!strcmp(name,"AppleSMC"));
    return NULL;
}
static io_service_t fixtureFind(mach_port_t port, CFDictionaryRef matching) {
    assert(port==kIOMainPortDefault && !matching);
    return test.fault==NO_SERVICE ? 0:44;
}
static kern_return_t fixtureOpen(io_service_t service,task_port_t task,uint32_t interface,io_connect_t *address) {
    assert(service==44 && task==mach_task_self() && interface==0 && address && ++test.opens==1);
    if(test.fault==NO_ACCESS) return KERN_FAILURE;
    *address=42;
    return KERN_SUCCESS;
}
static kern_return_t fixtureRelease(io_object_t service) {
    assert(service==44 && ++test.releases==1);
    return KERN_SUCCESS;
}
static kern_return_t fixtureClose(io_connect_t connection) {
    assert(connection==42 && ++test.closes==1);
    return KERN_SUCCESS;
}
static kern_return_t fixtureCall(mach_port_t channel,uint32_t selector,const void *input,size_t count,void *output,size_t *size) {
    assert(channel==42 && selector==2 && input && output && size && count==80 && *size==80);
    const YSKFanPacket *request=input;
    YSKFanPacket *answer=output;
    const uint32_t keys[]={0x464e756d,0x46304163,0x46304d6e,0x46304d78,0x46314163,0x46314d6e,0x46314d78};
    unsigned slot=0;
    while(slot<7 && request->key!=keys[slot]) slot++;
    assert(slot<7 && (request->operation==9 || request->operation==5));
    const int read=request->operation==5;
    const int step=2*(int)slot+read;
    assert(!(test.seen & (1u<<step)));
    if(read)assert(test.seen & (1u<<(step-1)));
    test.seen|=(1u<<step);
    test.requests++;
    assert(test.requests<=14);
    YSKFanPacket blank={0};
    blank.key=keys[slot];
    blank.operation=read ? 5:9;
    uint32_t length=!slot ? 1:slot<=3 ? 4:2;
    blank.length=read ? length:0;
    assert(!memcmp(request,&blank,80)); // Never send values, data flags or additional fields.
    if(!read) {
        answer->length=length;
        answer->format=!slot ? 0x75693820u:slot<=3 ? 0x666c7420u:0x66706532u;
    } else if(!slot) {
        answer->value[0]=(unsigned char)test.fans;
    } else if(slot<=3) {
        float value=(float)(slot*1000);
        memcpy(answer->value,&value,sizeof(value));
    } else {
        unsigned value=slot*4000;
        answer->value[0]=(uint8_t)(value>>8);
        answer->value[1]=(uint8_t)value;
    }
    if(test.packet==step) {
        switch(test.fault) {
            case ERROR_REPLY:return KERN_FAILURE;
            case SHORT_REPLY:*size=48;break;
            case BAD_RESULT:answer->result=1;break;
            case BAD_STATE:answer->state=1;break;
            case BAD_FORMAT:answer->format=0;break;
            case BAD_LENGTH:answer->length=UINT32_MAX;break;
            case COMBO:answer->length=length==4 ? 2:4;break;
            default:break;
        }
    }
    return KERN_SUCCESS;
}

static void probe(enum Fault fault,int count,int packet) {
    memset(&test,0,sizeof(test));
    test.fans=count;test.fault=fault;test.packet=packet;
    int32_t result[]={-12,-12,-12,-12,-12,-12,-999};
    const int n=planetFanReadings(result,6);
    assert(result[6]==-999);
    assert(test.opens==(fault!=NO_SERVICE) && test.releases==test.opens);
    assert(test.closes==(fault!=NO_SERVICE && fault!=NO_ACCESS));
    const int wanted=fault==NO_SERVICE ? -2:fault==NO_ACCESS ? -3:count>2 || (packet>=0 && packet<2) ? -4:count;
    assert(n==wanted);
    const int calls=n==-4 ? (packet==0 ? 1:2):n<0 ? 0:2*(1+3*n)-(packet>0 && packet%2==0);
    assert(test.requests==calls);
    for(int i=1;i<=6;i++) {
        const int valid=n>0 && i<=n*3 && (packet<0 || packet/2!=i);
        assert(result[i-1]==(valid ? i*1000:-1));
    }
}
int main(void) {
    for(int i=0;i<256;i++)probe(OK,i,-1);
    probe(NO_SERVICE,2,-1);
    probe(NO_ACCESS,2,-1);
    unsigned faults=0;
    for(unsigned type=ERROR_REPLY;type<=COMBO;type++){
        for(int packet=0;packet<14;packet++) {
            if(type>=BAD_FORMAT && packet%2)continue;
            probe((enum Fault)type,2,packet);
            faults++;
        }
    }
    for(unsigned bits=0;bits<=UINT16_MAX;bits++) {
        const uint8_t sample[]={(uint8_t)(bits>>8),(uint8_t)bits};
        int32_t value=-1;
        const int valid=planetRPMValue(sample,2,0x66706532u,&value);
        assert(valid==(bits<=64000));
        assert(value==(valid ? (int32_t)((bits+2)/4):-1));
    }
    printf("PASS fake fan interface: 256 device counts, two connection refusals, %u packet faults, all 65536 fixed-point inputs; telemetry requests only\n",faults);
    return 0;
}
