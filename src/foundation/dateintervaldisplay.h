/* Pure display plan for ordinary date interval labels. The endpoint strings
 * and civil day equality are supplied by the same configured date formatter
 * and calendar. No clock, timezone database or date arithmetic here. */
#ifndef MW_DATEINTERVALDISPLAY_H
#define MW_DATEINTERVALDISPLAY_H
#include <stdbool.h>
typedef enum {
    MWIntervalSingle,MWIntervalTwoEndpoints,MWIntervalTimeSuffix,MWIntervalAddDates
} MWIntervalDisplayPlan;
static inline MWIntervalDisplayPlan mw_interval_display_plan(bool date,bool time,bool custom,bool sameDay,bool equal) {
    if(!sameDay&&time&&!date)return MWIntervalAddDates;
    if(equal)return MWIntervalSingle;
    if(sameDay&&date&&time&&!custom)return MWIntervalTimeSuffix;
    return MWIntervalTwoEndpoints;
}
#endif
