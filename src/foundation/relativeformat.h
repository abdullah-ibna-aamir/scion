/* Ordinary English relative-time selection model. Explicit components use
 * their least granular nonzero unit. Numeric elapsed time selects a bounded
 * whole unit, not calendar-relative DST or locale-specific thresholds. */
#ifndef SCION_FOUNDATION_RELATIVEFORMAT_H
#define SCION_FOUNDATION_RELATIVEFORMAT_H
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>

typedef enum { MWRelYear,MWRelMonth,MWRelWeek,MWRelDay,MWRelHour,MWRelMinute,MWRelSecond } MWRelUnit;
typedef struct { MWRelUnit unit; int64_t amount; } MWRelValue;
static inline bool mw_relative_select(const int64_t values[7],MWRelValue *r){
    int first=-1;
    for(int i=0;i<7;i++)if(values[i]!=INT64_MAX){if(first<0)first=i;if(values[i]){*r=(MWRelValue){(MWRelUnit)i,values[i]};return true;}}
    *r=(MWRelValue){first<0?MWRelSecond:(MWRelUnit)first,0};return true;
}
static inline bool mw_relative_elapsed(double secs,MWRelValue *r){
    if(!__builtin_isfinite(secs)||__builtin_fabs(secs)>=9.0e18)return false;
    static const int64_t seconds[]={31536000,2592000,604800,86400,3600,60,1};
    double a=__builtin_fabs(secs);
    for(int i=0;i<7;i++)if(a>=seconds[i]||i==6){
        int64_t k=(int64_t)(a/(double)seconds[i]);
        *r=(MWRelValue){(MWRelUnit)i,secs<0?-k:k};return true;
    }
    return false;
}
static inline const char *mw_relative_named(MWRelValue r){
    static const char *past[]={"last year","last month","last week","yesterday",0,0,0};
    static const char *present[]={"this year","this month","this week","today","this hour","this minute","now"};
    static const char *future[]={"next year","next month","next week","tomorrow",0,0,0};
    return r.amount==-1?past[r.unit]:r.amount==0?present[r.unit]:r.amount==1?future[r.unit]:0;
}
static inline const char *mw_relative_unit(MWRelValue r,bool shortened){
    static const char *full[]={"year","month","week","day","hour","minute","second"};
    static const char *plural[]={"years","months","weeks","days","hours","minutes","seconds"};
    static const char *short_one[]={"yr.","mo.","wk.","day","hr.","min.","sec."};
    static const char *short_many[]={"yr.","mo.","wk.","days","hr.","min.","sec."};
    bool singular=r.amount==1||r.amount==-1;
    return shortened?(singular?short_one[r.unit]:short_many[r.unit]):(singular?full[r.unit]:plural[r.unit]);
}
#endif
