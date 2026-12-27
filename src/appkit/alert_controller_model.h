#ifndef MW_ALERT_CONTROLLER_MODEL_H
#define MW_ALERT_CONTROLLER_MODEL_H
#include <stddef.h>
typedef enum { MWAlertNoKey=0,MWAlertReturnKey,MWAlertEscapeKey,MWAlertDiscardKey } MWAlertKey;
static inline MWAlertKey mw_alert_key(size_t index,int cancel,int discard) {
    if(cancel)return MWAlertEscapeKey;
    if(index==0)return MWAlertReturnKey;
    return discard?MWAlertDiscardKey:MWAlertNoKey;
}
/* An existing child is removed before inserting at the requested slot.
 * A requested endpoint remains an append after the old slot is removed. */
static inline size_t mw_controller_insertion_slot(size_t requested,size_t countAfterRemoval){
    return requested<countAfterRemoval?requested:countAfterRemoval;
}
#endif
