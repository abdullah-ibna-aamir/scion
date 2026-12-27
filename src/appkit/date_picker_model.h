#ifndef MW_DATE_PICKER_MODEL_H
#define MW_DATE_PICKER_MODEL_H
#include <float.h>
#include <math.h>
typedef struct {double start,extent;} MWDatePickerRange;
typedef enum {MWDateNone,MWDateMonth,MWDateDay} MWDatePart;
typedef enum {MWTimeNone,MWTimeMinute,MWTimeSecond} MWTimePart;
typedef struct {MWDatePart date;MWTimePart time;int era;} MWDatePickerElements;
static inline MWDatePickerRange mw_date_picker_bound(double start,double extent,int hasMin,double min,int hasMax,double max){
    if(hasMin&&start<min)start=min;
    if(hasMax&&start>max)start=max;
    if(!isfinite(extent)||extent<0)extent=0;
    if(hasMax)extent=fmin(extent,fmax(0,max-start));
    if(start>0)extent=fmin(extent,DBL_MAX-start);
    return(MWDatePickerRange){start,extent};
}
static inline MWDatePickerElements mw_date_picker_elements(unsigned long flags) {
    return(MWDatePickerElements){
        (flags&0xe0)==0xe0?MWDateDay:(flags&0xc0)==0xc0?MWDateMonth:MWDateNone,
        (flags&0xe)==0xe?MWTimeSecond:(flags&0xc)==0xc?MWTimeMinute:MWTimeNone,
        (flags&0x100)!=0
    };
}
#endif
